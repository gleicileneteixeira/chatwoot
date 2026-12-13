# Sincronização dos dois lados entre o Chatwoot e o Google.
#
# Agenda: tarefa agendada aqui (Event kind=activity com scheduled_at)
# vira evento no Google; resolver aqui marca o evento como concluído lá
# (prefixo ✓, sem apagar o histórico); evento criado lá (aniversário
# etc.) entra no espelho local e aparece na tela de Agendamentos.
#
# Contatos: contato com email/telefone vira contato no Google e
# vice-versa, casando por email/telefone e pelo vínculo gravado,
# sem duplicar e sem apagar campo com valor vazio.
class Google::SyncService
  def initialize(connection)
    @connection = connection
    @api = Google::ApiClient.new(connection)
  end

  def perform
    push_tasks if @connection.sync_calendar
    pull_calendar_events if @connection.sync_calendar
    sync_contacts if @connection.sync_contacts
    @connection.update!(last_synced_at: Time.current, last_error: nil)
  rescue StandardError => e
    @connection.update!(last_error: e.message.truncate(500))
    raise
  end

  private

  # ---- Agenda: daqui para o Google ----

  def push_tasks
    tasks = Event.where(account_id: @connection.account_id, kind: 'activity')
                 .where.not(scheduled_at: nil)
                 .where('scheduled_at >= ?', 30.days.ago)
    tasks.find_each do |task|
      link = link_for('Event', task.id)
      payload = calendar_payload(task)
      if link
        @api.patch(calendar_event_url(link.google_id), payload)
        link.update!(last_synced_at: Time.current)
      elsif !task.done?
        created = @api.post(calendar_events_url, payload)
        GoogleSyncLink.create!(google_connection: @connection, syncable_type: 'Event',
                               syncable_id: task.id, google_id: created['id'],
                               last_synced_at: Time.current)
      end
    end
  end

  def calendar_payload(task)
    title = task.done? ? "✓ #{task.title}" : task.title
    {
      summary: title,
      description: [task.content, task.contact&.name].compact_blank.join("\n"),
      start: { dateTime: task.scheduled_at.iso8601 },
      end: { dateTime: (task.scheduled_at + 30.minutes).iso8601 },
      extendedProperties: { private: { chatwoot_event_id: task.id.to_s } }
    }
  end

  # ---- Agenda: do Google para cá (espelho) ----

  def pull_calendar_events
    window_start = 7.days.ago
    window_end = 90.days.from_now
    data = @api.get(calendar_events_url,
                    timeMin: window_start.iso8601, timeMax: window_end.iso8601,
                    singleEvents: true, orderBy: 'startTime', maxResults: 250)
    seen = []
    Array(data['items']).each do |item|
      starts_at = parse_google_time(item['start'])
      next if starts_at.blank?

      seen << item['id']
      event = @connection.google_calendar_events.find_or_initialize_by(google_id: item['id'])
      event.update!(
        title: item['summary'].presence || '(sem título)',
        description: item['description'],
        starts_at: starts_at,
        ends_at: parse_google_time(item['end']),
        all_day: item.dig('start', 'date').present?,
        html_link: item['htmlLink'],
        google_updated_at: item['updated']
      )
    end
    @connection.google_calendar_events
               .where(starts_at: window_start..window_end)
               .where.not(google_id: seen)
               .destroy_all
  end

  def parse_google_time(value)
    return nil if value.blank?
    return Time.zone.parse(value['date']) if value['date'].present?

    Time.zone.parse(value['dateTime'].to_s)
  end

  # ---- Contatos dos dois lados ----

  def sync_contacts
    push_contacts
    pull_contacts
  end

  def push_contacts
    Contact.where(account_id: @connection.account_id)
           .where('email <> ? OR phone_number IS NOT NULL', '')
           .find_each do |contact|
      link = link_for('Contact', contact.id)
      body = people_payload(contact)
      if link
        current = @api.get("#{Google::ApiClient::PEOPLE_BASE}/#{link.google_id}",
                           personFields: 'names,emailAddresses,phoneNumbers,metadata')
        body['etag'] = current['etag']
        @api.patch("#{Google::ApiClient::PEOPLE_BASE}/#{link.google_id}:updateContact",
                   body.merge(updatePersonFields: 'names,emailAddresses,phoneNumbers'))
        link.update!(last_synced_at: Time.current)
      else
        created = @api.post("#{Google::ApiClient::PEOPLE_BASE}/people:createContact", body)
        GoogleSyncLink.create!(google_connection: @connection, syncable_type: 'Contact',
                               syncable_id: contact.id, google_id: created['resourceName'],
                               last_synced_at: Time.current)
      end
    end
  end

  def pull_contacts
    page_token = nil
    loop do
      data = @api.get("#{Google::ApiClient::PEOPLE_BASE}/people/me/connections",
                      personFields: 'names,emailAddresses,phoneNumbers',
                      pageSize: 200, pageToken: page_token)
      Array(data['connections']).each { |person| upsert_contact(person) }
      page_token = data['nextPageToken']
      break if page_token.blank?
    end
  end

  def upsert_contact(person)
    email = person.dig('emailAddresses', 0, 'value').to_s.downcase.presence
    phone = person.dig('phoneNumbers', 0, 'canonicalForm').presence ||
            person.dig('phoneNumbers', 0, 'value').presence
    return if email.blank? && phone.blank?
    return if GoogleSyncLink.exists?(google_connection: @connection, google_id: person['resourceName'])

    account = @connection.account
    contact = (email && account.contacts.find_by('lower(email) = ?', email)) ||
              (phone && account.contacts.find_by(phone_number: phone)) ||
              account.contacts.new
    contact.name = person.dig('names', 0, 'displayName').presence || contact.name
    contact.email = email if email.present? && contact.email.blank?
    contact.phone_number = phone if phone.present? && contact.phone_number.blank? && phone.start_with?('+')
    return unless contact.save

    GoogleSyncLink.create!(google_connection: @connection, syncable_type: 'Contact',
                           syncable_id: contact.id, google_id: person['resourceName'],
                           last_synced_at: Time.current)
  end

  def people_payload(contact)
    body = { names: [{ givenName: contact.name.presence || contact.email }] }
    body[:emailAddresses] = [{ value: contact.email }] if contact.email.present?
    body[:phoneNumbers] = [{ value: contact.phone_number }] if contact.phone_number.present?
    body
  end

  def link_for(type, id)
    @connection.google_sync_links.find_by(syncable_type: type, syncable_id: id)
  end

  def calendar_events_url
    "#{Google::ApiClient::CALENDAR_BASE}/calendars/#{ERB::Util.url_encode(@connection.calendar_id)}/events"
  end

  def calendar_event_url(google_id)
    "#{calendar_events_url}/#{ERB::Util.url_encode(google_id)}"
  end
end
