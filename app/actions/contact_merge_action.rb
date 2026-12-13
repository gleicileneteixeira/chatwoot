# Mescla dois contatos duplicados: o contato principal (base) fica e o
# duplicado (mergee) é absorvido, levando conversas, negócios (principal
# e adicionais), tarefas/eventos, notas, etiquetas, agendamentos e canais
# (contact_inboxes), sem perder histórico. Tudo numa transação: se algo
# falhar, nada muda. Referência: Contact::Merge do CRM.
class ContactMergeAction
  include Events::Types
  pattr_initialize [:account!, :base_contact!, :mergee_contact!]

  # Campos do duplicado que preenchem o principal quando ele está vazio.
  # Preenchido do principal nunca é sobrescrito.
  MERGABLE_ATTRIBUTE_KEYS = %w[
    identifier name middle_name last_name email phone_number whatsapp_username
    bsuid location country_code company_id additional_attributes custom_attributes
  ].freeze

  def perform
    # This case happens when an agent updates a contact email in dashboard,
    # while the contact also update his email via email collect box
    return @base_contact if base_contact.id == mergee_contact.id

    ActiveRecord::Base.transaction do
      validate_contacts
      lock_contacts
      merge_conversations
      merge_messages
      merge_contact_inboxes
      merge_contact_notes
      merge_deals
      merge_events
      merge_scheduled_messages
      merge_csat_responses
      merge_group_contacts
      merge_calls
      merge_and_remove_mergee_contact
    end
    @base_contact
  end

  # Contagens do que o duplicado leva junto, para a tela de confirmação.
  def preview
    {
      conversations_count: Conversation.where(contact_id: @mergee_contact.id).count,
      deals_count: Deal.where(contact_id: @mergee_contact.id).count,
      additional_deals_count: DealContact.where(contact_id: @mergee_contact.id).count,
      tasks_count: Event.where(contact_id: @mergee_contact.id, kind: 'activity').count,
      events_count: Event.where(contact_id: @mergee_contact.id).count,
      notes_count: Note.where(contact_id: @mergee_contact.id).count,
      scheduled_messages_count: scheduled_messages_count,
      labels: @mergee_contact.label_list.to_a
    }
  end

  private

  def validate_contacts
    return if belongs_to_account?(@base_contact) && belongs_to_account?(@mergee_contact)

    raise StandardError, 'contact does not belong to the account'
  end

  def belongs_to_account?(contact)
    @account.id == contact.account_id
  end

  # Trava as duas linhas em ordem de id para duas mesclagens simultâneas
  # não se cruzarem nem gerarem deadlock.
  def lock_contacts
    [@base_contact, @mergee_contact].sort_by(&:id).each(&:lock!)
  end

  def merge_conversations
    Conversation.where(contact_id: @mergee_contact.id).update_all(contact_id: @base_contact.id) # rubocop:disable Rails/SkipsModelValidations
  end

  def merge_contact_notes
    Note.where(contact_id: @mergee_contact.id, account_id: @mergee_contact.account_id)
        .update_all(contact_id: @base_contact.id) # rubocop:disable Rails/SkipsModelValidations
  end

  def merge_messages
    Message.where(sender: @mergee_contact).update_all(sender_id: @base_contact.id) # rubocop:disable Rails/SkipsModelValidations
  end

  # Canais: se o principal já tem o mesmo canal (mesma caixa e mesmo
  # source_id), as conversas do duplicado passam a apontar para o canal
  # do principal e o canal repetido sai; senão o canal muda de dono.
  def merge_contact_inboxes
    base_inboxes = @base_contact.contact_inboxes.index_by { |ci| [ci.inbox_id, ci.source_id] }
    @mergee_contact.contact_inboxes.find_each do |contact_inbox|
      existing = base_inboxes[[contact_inbox.inbox_id, contact_inbox.source_id]]
      if existing
        Conversation.where(contact_inbox_id: contact_inbox.id)
                    .update_all(contact_inbox_id: existing.id) # rubocop:disable Rails/SkipsModelValidations
        contact_inbox.destroy!
      else
        contact_inbox.update!(contact_id: @base_contact.id)
      end
    end
  end

  # Negócios em que o duplicado é o contato principal passam para o
  # principal (se o principal era contato adicional deles, sai da lista
  # de adicionais para não duplicar). Negócios em que o duplicado é
  # apenas adicional: o principal entra no lugar dele, salvo se já for
  # o principal ou já estiver como adicional naquele negócio.
  def merge_deals
    deal_ids = Deal.where(contact_id: @mergee_contact.id).pluck(:id)
    if deal_ids.any?
      DealContact.where(deal_id: deal_ids, contact_id: @base_contact.id).delete_all
      Deal.where(id: deal_ids).update_all(contact_id: @base_contact.id) # rubocop:disable Rails/SkipsModelValidations
    end

    DealContact.where(contact_id: @mergee_contact.id).find_each do |deal_contact|
      if deal_contact.deal.contact_id == @base_contact.id ||
         DealContact.exists?(deal_id: deal_contact.deal_id, contact_id: @base_contact.id)
        deal_contact.destroy!
      else
        deal_contact.update!(contact_id: @base_contact.id)
      end
    end
  end

  # Tarefas e histórico (linha do tempo) do duplicado, incluindo os
  # eventos ligados aos negócios que acabaram de mudar de dono.
  def merge_events
    Event.where(contact_id: @mergee_contact.id).update_all(contact_id: @base_contact.id) # rubocop:disable Rails/SkipsModelValidations
  end

  def merge_scheduled_messages
    return unless defined?(ScheduledMessage)

    ScheduledMessage.where(contact_id: @mergee_contact.id)
                    .update_all(contact_id: @base_contact.id) # rubocop:disable Rails/SkipsModelValidations
  end

  def scheduled_messages_count
    return 0 unless defined?(ScheduledMessage)

    ScheduledMessage.where(contact_id: @mergee_contact.id).count
  end

  def merge_csat_responses
    CsatSurveyResponse.where(contact_id: @mergee_contact.id)
                      .update_all(contact_id: @base_contact.id) # rubocop:disable Rails/SkipsModelValidations
  end

  # Participação em conversas de grupo, sem repetir quem já está lá.
  def merge_group_contacts
    GroupContact.where(contact_id: @mergee_contact.id).find_each do |group_contact|
      already_there = group_contact.conversation.contact_id == @base_contact.id ||
                      GroupContact.exists?(conversation_id: group_contact.conversation_id, contact_id: @base_contact.id)
      if already_there
        group_contact.destroy!
      else
        group_contact.update!(contact_id: @base_contact.id)
      end
    end
  end

  def merge_calls
    return unless defined?(Call) && Call.table_exists?

    Call.where(contact_id: @mergee_contact.id).update_all(contact_id: @base_contact.id) # rubocop:disable Rails/SkipsModelValidations
  end

  def merge_and_remove_mergee_contact
    merged_attributes = merged_contact_attributes
    merged_labels = (@base_contact.label_list.to_a + @mergee_contact.label_list.to_a).uniq

    preserve_mergee_avatar
    @mergee_contact.reload.destroy!
    Rails.configuration.dispatcher.dispatch(CONTACT_MERGED, Time.zone.now, contact: @base_contact,
                                                                           tokens: [@base_contact.contact_inboxes.filter_map(&:pubsub_token)])
    merged_attributes[:label_list] = merged_labels if merged_labels.any?
    @base_contact.update!(merged_attributes)
  end

  def merged_contact_attributes
    base_attributes = @base_contact.attributes.slice(*MERGABLE_ATTRIBUTE_KEYS)
    mergee_attributes = @mergee_contact.attributes.slice(*MERGABLE_ATTRIBUTE_KEYS)

    merged = mergee_attributes.merge(base_attributes) do |_key, mergee_value, base_value|
      merge_attribute_value(mergee_value, base_value)
    end
    merged.compact_blank!
    merged[:blocked] = true if @mergee_contact.blocked?
    merged[:contact_type] = [@base_contact.contact_type, @mergee_contact.contact_type].max_by { |type| Contact.contact_types[type] }
    last_activity_at = [@base_contact.last_activity_at, @mergee_contact.last_activity_at].compact.max
    merged[:last_activity_at] = last_activity_at if last_activity_at
    merged
  end

  # Valor preenchido do principal vence; vazio do principal é preenchido
  # pelo duplicado. Em atributos personalizados/adicionais (hash), a
  # regra vale chave a chave, inclusive aninhado.
  def merge_attribute_value(mergee_value, base_value)
    if mergee_value.is_a?(Hash) && base_value.is_a?(Hash)
      mergee_value.merge(base_value) { |_key, inner_mergee, inner_base| merge_attribute_value(inner_mergee, inner_base) }
    elsif base_value.blank?
      mergee_value
    else
      base_value
    end
  end

  def preserve_mergee_avatar
    return if @base_contact.avatar.attached?
    return unless @mergee_contact.avatar.attached?

    @base_contact.avatar.attach(@mergee_contact.avatar.blob)
  end
end
