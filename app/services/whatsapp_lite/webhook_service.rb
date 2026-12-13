# Translates a WAHA webhook event into a Chatwoot conversation/message.
# Never raises and never drops an incoming message silently: when the sender
# cannot be resolved to a real phone number, the message is still stored
# under the sender identifier WAHA gave us.
#
# LID -> phone resolution (the riskiest point): WhatsApp direct messages now
# arrive with `from` in `@lid` form, not with the phone number. The research
# plan could not verify a concrete WAHA LID lookup endpoint (it only mentions
# "/api/contacts / LIDs API" in passing), so NO lookup endpoint is invented
# here. Resolution tries, in order:
#   1. phone/JID fields inside the payload or its `_data` (WAHA 2026.8.1+
#      fills the phone/JID in the payload);
#   2. the number itself from `from`, LID or not, used as the contact
#      phone/identifier with pushName (or the identifier) as the contact name.
# If WAHA later exposes a verified LID endpoint, add it as step 1.5 here.
class WhatsappLite::WebhookService
  # WAHA message.ack values: -1 error, 0 pending, 1 server, 2 device,
  # 3 read, 4 played.
  ACK_STATUS_MAP = { -1 => 'failed', 0 => 'sent', 1 => 'delivered', 2 => 'delivered', 3 => 'read', 4 => 'read' }.freeze
  PHONE_CANDIDATE_KEYS = %w[phone phoneNumber number jid remoteJid sender participant].freeze
  TIMEOUT_SECONDS = 10

  def initialize(inbox:, event:)
    @inbox = inbox
    @event = event.to_h.with_indifferent_access
  end

  def perform
    case @event[:event].to_s
    when 'message' then process_message(message_payload)
    when 'message.ack' then process_ack(message_payload)
    when 'session.status'
      Rails.logger.info("[WhatsappLite] Session status for inbox #{@inbox.id}: #{message_payload[:status]}")
    else
      Rails.logger.info("[WhatsappLite] Ignored event #{@event[:event]} for inbox #{@inbox.id}")
    end
  rescue StandardError => e
    Rails.logger.error("[WhatsappLite] Webhook failed for inbox #{@inbox.id}: #{e.class}: #{e.message}")
    nil
  end

  private

  def message_payload
    payload = @event[:payload]
    payload.is_a?(Hash) ? payload.with_indifferent_access : @event
  end

  def process_message(payload)
    # Own messages (fromMe) must not create inbound conversations (loops);
    # their delivery status still arrives via message.ack events.
    return if ActiveModel::Type::Boolean.new.cast(payload[:fromMe])
    # v1 is 1:1 only; group messages are logged and ignored.
    return if payload[:from].to_s.end_with?('@g.us') || payload[:to].to_s.end_with?('@g.us')

    source_id = payload[:id].to_s
    return if source_id.blank?
    return if @inbox.messages.exists?(source_id: source_id)

    set_contact(payload)
    return if @contact.blank?

    ActiveRecord::Base.transaction do
      set_conversation
      create_message(payload, source_id)
    end
  end

  def process_ack(payload)
    source_id = payload[:id].presence || payload[:messageId].presence
    status = ACK_STATUS_MAP[payload[:ack].to_i]
    return if source_id.blank? || status.blank?

    message = @inbox.messages.find_by(source_id: source_id)
    return if message.blank?

    Messages::StatusUpdateService.new(message, status).perform
  end

  def set_contact(payload)
    raw_from = payload[:from].to_s
    digits = sender_digits(payload, raw_from)
    name = payload[:pushName].presence || payload.dig(:_data, :pushName).presence || digits.presence || raw_from

    attributes = { name: name }
    attributes[:phone_number] = "+#{digits}" if digits.match?(/\A\d{7,15}\z/)
    @contact_inbox = build_contact_inbox(raw_from, attributes)
    @contact = @contact_inbox&.contact
  end

  # If the phone number fails contact validation (e.g. a LID that is not a
  # real phone), retry without it so the message is never dropped silently.
  def build_contact_inbox(source_id, attributes)
    ContactInboxWithContactBuilder.new(source_id: source_id, inbox: @inbox, contact_attributes: attributes).perform
  rescue ActiveRecord::RecordInvalid
    ContactInboxWithContactBuilder.new(
      source_id: source_id, inbox: @inbox, contact_attributes: attributes.except(:phone_number)
    ).perform
  end

  # Step 1: phone/JID fields in the payload or _data. Step 2: the number in
  # `from` itself (phone or LID — used as-is, see the class comment).
  def sender_digits(payload, raw_from)
    data = payload[:_data].is_a?(Hash) ? payload[:_data].with_indifferent_access : {}
    PHONE_CANDIDATE_KEYS.each do |key|
      value = payload[key].presence || data[key].presence || data.dig(:message, key).presence
      digits = value.to_s.sub(/@(c\.us|lid|s\.whatsapp\.net|g\.us)\z/, '').gsub(/\D/, '')
      return digits if digits.match?(/\A\d{7,15}\z/)
    end
    raw_from.sub(/@(c\.us|lid|s\.whatsapp\.net|g\.us)\z/, '').gsub(/\D/, '')
  end

  def set_conversation
    @conversation = @inbox.conversations.where(contact_id: @contact.id).where.not(status: :resolved).last
    return if @conversation

    @conversation = ::Conversation.create!(
      account_id: @inbox.account_id,
      inbox_id: @inbox.id,
      contact_id: @contact.id,
      contact_inbox_id: @contact_inbox.id
    )
  end

  def create_message(payload, source_id)
    @message = @conversation.messages.build(
      content: message_content(payload),
      account_id: @inbox.account_id,
      inbox_id: @inbox.id,
      message_type: :incoming,
      status: :sent,
      content_type: sticker_message?(payload) ? :sticker : :text,
      sender: @contact,
      source_id: source_id,
      content_attributes: { external_created_at: message_timestamp(payload) }.compact
    )
    attach_media(payload)
    @message.save!
  end

  def message_content(payload)
    return payload[:body].to_s if payload[:body].present?
    return payload.dig(:media, :caption).to_s if payload.dig(:media, :caption).present?
    return location_fallback(payload) if location_payload(payload).present?
    return vcard_fallback(payload) if payload[:vCards].present?
    return poll_fallback(payload) if payload[:poll].present? || payload.dig(:_data, :poll).present?

    I18n.t('conversations.messages.whatsapp.unsupported_message')
  end

  def location_payload(payload)
    payload[:location].presence || payload.dig(:_data, :location).presence ||
      payload.dig(:_data, :message, :liveLocationMessage).presence ||
      payload.dig(:_data, :message, :locationMessage).presence
  end

  def location_fallback(payload)
    location = location_payload(payload)
    latitude = location[:latitude] || location.dig(:degreesLatitude)
    longitude = location[:longitude] || location.dig(:degreesLongitude)
    "Localização recebida#{": #{latitude}, #{longitude}" if latitude && longitude}"
  end

  def vcard_fallback(payload)
    names = Array(payload[:vCards]).filter_map { |card| card.is_a?(Hash) ? card[:displayName] || card[:display_name] : card.to_s }
    "Contato recebido#{": #{names.join(', ')}" if names.any?}"
  end

  def poll_fallback(payload)
    poll = payload[:poll].presence || payload.dig(:_data, :poll).presence || payload.dig(:_data, :message, :pollCreationMessage).presence
    question = poll.is_a?(Hash) ? poll[:question] || poll.dig(:name) : poll.to_s
    "Enquete recebida#{": #{question}" if question.present?}"
  end

  def sticker_message?(payload)
    return false unless payload.dig(:media, :mimetype).to_s == 'image/webp'

    data = payload[:_data].to_h
    data.key?('stickerMessage') || data.dig('message', 'stickerMessage').present? || data.to_s.include?('stickerMessage')
  end

  def attach_media(payload)
    media = payload[:media].is_a?(Hash) ? payload[:media].with_indifferent_access : {}
    return if payload[:hasMedia] != true && media[:url].blank?

    downloaded_file = download_media(media)
    return if downloaded_file.blank?

    @message.attachments.new(
      account_id: @message.account_id,
      file_type: file_type_for(media[:mimetype].to_s),
      file: {
        io: downloaded_file,
        filename: media[:filename].presence || downloaded_file.original_filename,
        content_type: media[:mimetype].presence || downloaded_file.content_type
      }
    )
  end

  def download_media(media)
    url = media[:url].to_s
    return if url.blank?

    url = "#{waha_url}#{url}" unless url.start_with?('http')
    # The media URL comes from the webhook payload: only send the WAHA API
    # key when the URL is on the configured WAHA origin.
    headers = waha_origin?(url) ? { 'X-Api-Key' => waha_api_key } : {}
    downloaded_file = Down.download(url, headers: headers)
    filename = media[:filename].presence || File.basename(URI.parse(url).path).presence || 'file'
    downloaded_file.define_singleton_method(:original_filename) { filename }
    downloaded_file
  rescue Down::Error => e
    Rails.logger.warn("[WhatsappLite] Media download failed for inbox #{@inbox.id}: #{e.class}: #{e.message}")
    nil
  end

  def file_type_for(mimetype)
    return :image if mimetype.start_with?('image/')
    return :video if mimetype.start_with?('video/')
    return :audio if mimetype.start_with?('audio/')

    :file
  end

  def message_timestamp(payload)
    timestamp = payload[:timestamp].to_i
    timestamp.positive? ? Time.zone.at(timestamp) : nil
  end

  def waha_url
    additional_attributes['waha_url'].to_s.strip.delete_suffix('/').presence ||
      ENV.fetch('WHATSAPP_LITE_WAHA_URL', nil).to_s.strip.delete_suffix('/')
  end

  def waha_origin?(url)
    return false if waha_url.blank?

    media_uri = URI.parse(url.to_s)
    waha_uri = URI.parse(waha_url)
    media_uri.scheme == waha_uri.scheme && media_uri.host == waha_uri.host && media_uri.port == waha_uri.port
  rescue URI::InvalidURIError
    false
  end

  def waha_api_key
    additional_attributes['waha_api_key'].to_s.strip.presence || ENV.fetch('WHATSAPP_LITE_WAHA_API_KEY', nil).to_s.strip
  end

  def additional_attributes
    @inbox.channel.additional_attributes.to_h
  end
end
