# == Schema Information
#
# Table name: conversation_flows
#
#  id           :bigint           not null, primary key
#  name         :string           default(""), not null
#  trigger_type :string           default("conversation_created"), not null
#  active       :boolean          default(TRUE), not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  account_id   :bigint           not null
#  inbox_id     :bigint
#
# Indexes
#
#  index_conversation_flows_on_account_id            (account_id)
#  index_conversation_flows_on_account_id_and_name   (account_id,name) UNIQUE
#  index_conversation_flows_on_inbox_id              (inbox_id)
#
class ConversationFlow < ApplicationRecord
  belongs_to :account
  belongs_to :inbox, optional: true
  has_many :steps, -> { order(:position) }, class_name: 'ConversationFlowStep', dependent: :destroy
  has_many :runs, dependent: :destroy

  # Automação robusta (136): conversa, mensagens, kanban e webhook
  # de entrada (o banco avisando o sistema) no mesmo construtor.
  TRIGGER_TYPES = %w[
    conversation_created message_received message_sent
    conversation_status_changed label_added
    deal_created deal_moved_to_stage deal_won deal_lost
    lead_column_changed deal_task_overdue
    webhook manual
  ].freeze

  validates :name, presence: true, uniqueness: { scope: :account_id }
  validates :trigger_type, inclusion: { in: TRIGGER_TYPES }
  validates :webhook_token, uniqueness: true, allow_nil: true

  before_create :ensure_webhook_token

  accepts_nested_attributes_for :steps, reject_if: :all_blank, allow_destroy: true

  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(:id) }

  def first_step
    steps.find { |step| step.block_type == 'start' } || steps.first
  end

  def applies_to?(conversation)
    return false unless active?
    return true if inbox_id.blank? || conversation.blank?

    conversation.inbox_id == inbox_id
  end

  # Condições do gatilho (trigger_config): palavra-chave, só conversa
  # sem atribuição, etapa/funil, etiqueta, status. Vazio = sempre.
  def trigger_matches?(message: nil, conversation: nil, deal: nil, label: nil, status: nil, lead_column_id: nil)
    config = trigger_config || {}
    return false if config['lead_column_id'].present? && lead_column_id.to_i != config['lead_column_id'].to_i
    return false if config['only_unassigned'] && conversation&.assignee_id.present?
    return false if config['stage_id'].present? && deal&.stage_id.to_i != config['stage_id'].to_i
    return false if config['pipeline_id'].present? && deal&.pipeline_id.to_i != config['pipeline_id'].to_i
    return false if config['label'].present? && label.to_s.downcase != config['label'].to_s.downcase
    return false if config['status'].present? && status.to_s != config['status'].to_s
    return true if message.blank?

    keywords = Array(config['keywords']).map { |k| k.to_s.strip.downcase }.reject(&:blank?)
    return true if keywords.empty?

    content = message.content.to_s.strip.downcase
    case config['keyword_operator'].to_s
    when 'equals' then keywords.include?(content)
    when 'starts_with' then keywords.any? { |k| content.start_with?(k) }
    when 'ends_with' then keywords.any? { |k| content.end_with?(k) }
    when 'not_contains' then keywords.none? { |k| content.include?(k) }
    else keywords.any? { |k| content.include?(k) }
    end
  end

  private

  def ensure_webhook_token
    self.webhook_token ||= SecureRandom.hex(16)
  end
end
