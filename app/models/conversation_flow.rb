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
    contact_updated deal_updated
    customer_no_reply date_approaching appointment_upcoming
    contact_created first_message task_completed
    webhook manual
  ].freeze

  validates :name, presence: true, uniqueness: { scope: :account_id }
  validates :trigger_type, inclusion: { in: TRIGGER_TYPES }
  validates :webhook_token, uniqueness: true, allow_nil: true

  before_create :ensure_webhook_token

  accepts_nested_attributes_for :steps, reject_if: :all_blank, allow_destroy: true

  # O mesmo bloco nunca entra duas vezes num salvamento: id
  # repetido mantém a primeira ocorrência, e bloco novo idêntico
  # ao outro do mesmo payload (mesma posição, tipo e config, a
  # assinatura da cópia empilhada) também só entra uma vez.
  # Bloco igual de propósito tem outra posição e passa normal.
  def steps_attributes=(attributes)
    list = attributes.is_a?(Hash) ? attributes.values : Array(attributes)
    seen_ids = {}
    seen_new = {}
    deduped = list.reject do |item|
      item = item.to_h.with_indifferent_access
      if item[:id].present?
        next true if seen_ids[item[:id].to_s]

        seen_ids[item[:id].to_s] = true
        false
      else
        key = [item[:position].to_s, item[:block_type].to_s, item[:config].to_json].join('|')
        next true if seen_new[key]

        seen_new[key] = true
        false
      end
    end
    super(deduped)
  end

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

  # Condições do gatilho (trigger_config): palavra-chave de entrada
  # (keywords), só conversa sem atribuição, etapa/funil, etiqueta,
  # status e pausa após resposta humana (human_pause_minutes: se um
  # atendente respondeu na conversa dentro dessa janela, a palavra
  # de entrada não dispara o bot por cima dele; 0/vazio = desligado,
  # comportamento antigo). Vazio = sempre.
  def trigger_matches?(message: nil, conversation: nil, deal: nil, label: nil, status: nil, lead_column_id: nil)
    config = trigger_config || {}
    return false if config['lead_column_id'].present? && lead_column_id.to_i != config['lead_column_id'].to_i
    return false if config['only_unassigned'] && conversation&.assignee_id.present?
    return false if human_recently_replied?(config, conversation, message)
    return false if config['stage_id'].present? && deal&.stage_id.to_i != config['stage_id'].to_i
    return false if config['pipeline_id'].present? && deal&.pipeline_id.to_i != config['pipeline_id'].to_i
    return false if config['label'].present? && label.to_s.downcase != config['label'].to_s.downcase
    return false if config['status'].present? && status.to_s != config['status'].to_s
    return true if message.blank?
    return false unless message_kind_matches?(config, message)

    keywords = Array(config['keywords']).map { |k| normalize_keyword(k) }.reject(&:blank?)
    return true if keywords.empty?

    content = normalize_keyword(message.content)
    case config['keyword_operator'].to_s
    when 'equals' then keywords.include?(content)
    when 'starts_with' then keywords.any? { |k| content.start_with?(k) }
    when 'ends_with' then keywords.any? { |k| content.end_with?(k) }
    when 'not_contains' then keywords.none? { |k| content.include?(k) }
    else keywords.any? { |k| content.include?(k) }
    end
  end

  private

  # Tipo da mensagem do gatilho (trigger_config['message_kind'],
  # padrão 'any' = qualquer, fluxos antigos intactos):
  # 'text' = texto presente e nenhum anexo; 'media' = anexo do tipo
  # escolhido em trigger_config['media_types'] (subset de
  # image/audio/video/file; vazio = todos) — anexo com legenda
  # conta como mídia, não como texto. Palavra-chave, se configurada,
  # continua conferindo o texto/legenda em qualquer tipo.
  def message_kind_matches?(config, message)
    case config['message_kind'].to_s
    when 'text'
      message.content.to_s.strip.present? && message_attachments(message).empty?
    when 'media'
      types = Array(config['media_types']).map { |type| type.to_s.strip.downcase }.reject(&:blank?)
      types = %w[image audio video file] if types.empty?
      message_attachments(message).any? { |attachment| types.include?(attachment.file_type.to_s) }
    else
      true
    end
  end

  def message_attachments(message)
    return [] unless message.respond_to?(:attachments) && message.attachments.present?

    message.attachments.to_a
  end

  # Palavra de entrada sem diferenciar maiúsculas nem acento
  # ("orcamento" casa com "orçamento").
  def normalize_keyword(text)
    ActiveSupport::Inflector.transliterate(text.to_s).downcase.strip
  end

  # Humano atendendo não é atropelado: mensagem enviada por usuário
  # (fluxo/automação envia sem sender humano) dentro da janela
  # configurada bloqueia novo disparo por mensagem recebida. A
  # própria mensagem enviada que dispara message_sent não conta.
  def human_recently_replied?(config, conversation, message)
    minutes = config['human_pause_minutes'].to_i
    return false if minutes <= 0 || conversation.blank?
    return false if message.present? && !message.incoming?

    conversation.messages.where(message_type: :outgoing, sender_type: 'User', private: false)
                .where('created_at > ?', minutes.minutes.ago).exists?
  end

  def ensure_webhook_token
    self.webhook_token ||= SecureRandom.hex(16)
  end
end
