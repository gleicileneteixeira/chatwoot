# == Schema Information
#
# Table name: account_users
#
#  id                       :bigint           not null, primary key
#  agent_permissions        :jsonb            default({}), not null
#  active_at                :datetime
#  auto_offline             :boolean          default(TRUE), not null
#  availability             :integer          default("online"), not null
#  role                     :integer          default("agent")
#  created_at               :datetime         not null
#  updated_at               :datetime         not null
#  account_id               :bigint
#  agent_capacity_policy_id :bigint
#  custom_role_id           :bigint
#  inviter_id               :bigint
#  user_id                  :bigint
#
# Indexes
#
#  index_account_users_on_account_id                (account_id)
#  index_account_users_on_agent_capacity_policy_id  (agent_capacity_policy_id)
#  index_account_users_on_custom_role_id            (custom_role_id)
#  index_account_users_on_user_id                   (user_id)
#  uniq_user_id_per_account_id                      (account_id,user_id) UNIQUE
#

class AccountUser < ApplicationRecord
  include AvailabilityStatusable

  belongs_to :account
  belongs_to :user
  belongs_to :inviter, class_name: 'User', optional: true
  belongs_to :agent_permission_profile, optional: true

  enum role: { agent: 0, administrator: 1 }
  enum availability: { online: 0, offline: 1, busy: 2 }

  accepts_nested_attributes_for :account

  after_create_commit :notify_creation, :create_notification_setting
  after_destroy :notify_deletion, :remove_user_from_account
  after_save :update_presence_in_redis, if: :saved_change_to_availability?
  after_commit :invalidate_filtered_unread_count_visibility, on: [:create, :destroy]
  after_update_commit :invalidate_filtered_unread_count_visibility_update, if: :filtered_unread_count_visibility_changed?

  validates :user_id, uniqueness: { scope: :account_id }

  def create_notification_setting
    setting = user.notification_settings.new(account_id: account.id)
    setting.selected_email_flags = NotificationSetting::DEFAULT_EMAIL_FLAGS
    setting.selected_push_flags = NotificationSetting::DEFAULT_PUSH_FLAGS
    setting.save!
  end

  def remove_user_from_account
    ::Agents::DestroyJob.perform_later(account, user)
  end

  def permissions
    administrator? ? ['administrator'] : ['agent']
  end

  # Permissões do atendente (Configurações > Permissões do atendente).
  # Guardadas em agent_permissions (jsonb). Sem nada salvo, vale o
  # comportamento de hoje: todas as abas, todas as conversas e todos os
  # negócios. Administradora nunca é restringida, para ela não se
  # trancar fora da própria conta.
  AGENT_PERMISSION_TABS = %w[leads conversations groups contacts kanban schedules reports settings].freeze
  CONVERSATION_VISIBILITIES = %w[all mine mine_and_unassigned].freeze
  DEAL_VISIBILITIES = %w[all mine].freeze

  def allowed_tabs
    return AGENT_PERMISSION_TABS if administrator?

    tabs = agent_permissions&.dig('tabs')
    return AGENT_PERMISSION_TABS unless tabs.is_a?(Array) && tabs.any?

    AGENT_PERMISSION_TABS & tabs.map(&:to_s)
  end

  def tab_allowed?(tab)
    allowed_tabs.include?(tab.to_s)
  end

  # all = todas; mine = só atribuídas a ele;
  # mine_and_unassigned = atribuídas a ele + não atribuídas.
  def conversation_visibility
    return 'all' if administrator?

    value = agent_permissions&.dig('conversation_visibility').to_s
    CONVERSATION_VISIBILITIES.include?(value) ? value : 'all'
  end

  # all = todos os negócios; mine = só os dele (responsável = ele).
  def deal_visibility
    return 'all' if administrator?

    value = agent_permissions&.dig('deal_visibility').to_s
    DEAL_VISIBILITIES.include?(value) ? value : 'all'
  end

  # Excluir negócio é só de administradora, salvo se ela liberar para
  # este atendente na tela de permissões.
  def can_delete_deals?
    administrator? || agent_permissions&.dig('can_delete_deals') == true
  end

  # Números sem acesso: telefones que este atendente não pode ver de
  # jeito nenhum (conversa, negócio, busca, notificação, contador).
  # Guardados só com dígitos; a comparação aceita com/sem DDI, com/sem
  # máscara e com/sem o 9 do celular brasileiro. Administradora nunca
  # é bloqueada.
  def blocked_phones
    return [] if administrator?

    Array(agent_permissions&.dig('blocked_phones')).map { |phone| self.class.normalize_phone(phone) }.reject(&:blank?).uniq
  end

  def self.normalize_phone(phone)
    phone.to_s.gsub(/\D/, '')
  end

  def self.phone_variants(phone)
    digits = normalize_phone(phone)
    return [] if digits.blank?

    variants = [digits]
    national = digits.start_with?('55') && digits.length > 11 ? digits[2..] : digits
    variants << national
    variants << "55#{national}" if national.length.in?([10, 11])
    if national.length == 11 && national[2] == '9'
      without_nine = national[0, 2] + national[3..]
      variants << without_nine << "55#{without_nine}"
    elsif national.length == 10
      with_nine = "#{national[0, 2]}9#{national[2..]}"
      variants << with_nine << "55#{with_nine}"
    end
    variants.uniq
  end

  def blocked_phone_variants
    blocked_phones.flat_map { |phone| self.class.phone_variants(phone) }.uniq
  end

  # Contatos da conta cujo telefone/identificador bate com um número
  # bloqueado. É a lista que some de todas as superfícies.
  def blocked_contact_ids
    variants = blocked_phone_variants
    return [] if variants.empty?

    account.contacts.where(
      "regexp_replace(COALESCE(contacts.phone_number, ''), '\\D', '', 'g') IN (:variants) OR " \
      "regexp_replace(COALESCE(contacts.identifier, ''), '\\D', '', 'g') IN (:variants)",
      variants: variants
    ).pluck(:id)
  end

  def blocked_contact?(contact)
    return false if blocked_phones.empty? || contact.nil?

    variants = blocked_phone_variants
    [contact.phone_number, contact.identifier].any? do |value|
      digits = self.class.normalize_phone(value)
      digits.present? && variants.include?(digits)
    end
  end

  # O que o front recebe no payload do usuário atual, já normalizado.
  # Os números bloqueados NÃO vão para o atendente: quem configura é a
  # administradora, na tela de permissões.
  def agent_permission_settings
    {
      tabs: allowed_tabs,
      conversation_visibility: conversation_visibility,
      deal_visibility: deal_visibility,
      can_delete_deals: can_delete_deals?
    }
  end

  def push_event_data
    {
      id: id,
      availability: availability,
      role: role,
      user_id: user_id
    }
  end

  private

  def notify_creation
    Rails.configuration.dispatcher.dispatch(AGENT_ADDED, Time.zone.now, account: account)
  end

  def notify_deletion
    Rails.configuration.dispatcher.dispatch(AGENT_REMOVED, Time.zone.now, account: account)
  end

  def update_presence_in_redis
    OnlineStatusTracker.set_status(account.id, user.id, availability)
  end

  def filtered_unread_count_visibility_changed?
    previous_changes.key?('role') || previous_changes.key?('custom_role_id') || previous_changes.key?('agent_permissions')
  end

  def invalidate_filtered_unread_count_visibility
    ::Conversations::UnreadCounts::FilteredCountInvalidator.new(account).user_visibility_changed!(user_id: user_id)
  end

  def invalidate_filtered_unread_count_visibility_update
    dispatch_account_cache_invalidated if invalidate_filtered_unread_count_visibility
  end

  def dispatch_account_cache_invalidated
    Rails.configuration.dispatcher.dispatch(ACCOUNT_CACHE_INVALIDATED, Time.zone.now, account: account, cache_keys: account.cache_keys)
  end
end

AccountUser.prepend_mod_with('AccountUser')
AccountUser.include_mod_with('Audit::AccountUser')
AccountUser.include_mod_with('Concerns::AccountUser')
