# == Schema Information
#
# Table name: deals
#
#  id                  :bigint           not null, primary key
#  amount_in_cents     :bigint           default(0), not null
#  custom_attributes   :jsonb            not null
#  lost_at             :datetime
#  lost_reason         :string           default(""), not null
#  name                :string           default(""), not null
#  position            :integer          default(1), not null
#  priority_level      :integer          default(0), not null
#  status              :integer          default(0), not null
#  won_at              :datetime
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  account_id          :bigint           not null
#  assignee_id         :bigint
#  contact_id          :bigint           not null
#  conversation_id     :bigint
#  creator_id          :bigint
#  pipeline_id         :bigint           not null
#  stage_id            :bigint           not null
#
# Indexes
#
#  index_deals_on_account_id_and_status  (account_id,status)
#  index_deals_on_conversation_id        (conversation_id)
#  index_deals_on_stage_id_and_position  (stage_id,position)
#
class Deal < ApplicationRecord
  belongs_to :account
  belongs_to :pipeline
  belongs_to :stage
  belongs_to :contact, touch: true
  belongs_to :conversation, optional: true
  belongs_to :creator, class_name: 'User', optional: true
  belongs_to :assignee, class_name: 'User', optional: true
  has_many :events, dependent: :destroy
  has_many :deal_notes, dependent: :destroy
  has_many :deal_products, dependent: :destroy
  has_many :products, through: :deal_products

  # Restauração de backup cria o negócio sem disparar automação/mensagem.
  attr_accessor :skip_automations

  enum status: { open: 0, won: 1, lost: 2 }
  enum priority_level: { none: 0, low: 1, medium: 2, high: 3 }, _prefix: true

  # Origem do negócio: quem chegou (inbound), prospecção ativa (outbound)
  # ou outro. Tipo do contato no negócio: pessoa física ou jurídica.
  SOURCES = %w[inbound outbound other].freeze
  CONTACT_TYPES = %w[individual company].freeze
  # Como o valor do negócio é definido: manual (como hoje) ou soma dos
  # produtos vinculados. Só afeta o negócio quando ela escolhe a soma.
  VALUE_MODES = %w[manual products_sum].freeze

  validates :name, presence: true
  validates :contact, presence: true
  validates :stage, presence: true
  validates :amount_in_cents, numericality: { greater_than_or_equal_to: 0 }
  validates :source, inclusion: { in: SOURCES }
  validates :contact_type, inclusion: { in: CONTACT_TYPES }
  validates :value_mode, inclusion: { in: VALUE_MODES }
  validate :stage_belongs_to_pipeline
  validate :records_belong_to_account

  before_validation :assign_pipeline_and_stage, :assign_contact_from_conversation
  before_validation :assign_position, on: :create
  before_save :track_status_change
  before_save :sync_amount_from_products, if: -> { value_mode == 'products_sum' }
  after_update_commit :record_history_event, if: :saved_change_to_stage_id_or_status?
  after_update_commit :trigger_stage_automation, if: :saved_change_to_stage_id?
  after_create_commit :trigger_pipeline_automations_on_create
  after_update_commit :trigger_pipeline_automations_on_update

  scope :ordered, -> { order(:position) }

  def next_event_planned
    events.planned.first
  end

  # Última troca de etapa (ou a criação, se nunca trocou). Calculado a
  # partir dos eventos já carregados para não gerar N+1 na listagem.
  def last_stage_change_at
    events.select { |event| event.kind == 'deal_stage_change' }.map(&:created_at).max || created_at
  end

  def mark_as_won!
    update!(status: :won)
  end

  def mark_as_lost!(lost_reason = '')
    update!(status: :lost, lost_reason: lost_reason)
  end

  # Categoria da pontuação: quente a partir do limite do funil, morno a
  # partir do limite menor, frio abaixo dele. Só faz sentido quando o
  # funil tem regras de pontuação; sem regras, o negócio fica sem pontos.
  def score_category
    hot_at = pipeline&.score_hot_threshold || 50
    warm_at = pipeline&.score_warm_threshold || 20
    return 'hot' if score >= hot_at
    return 'warm' if score >= warm_at

    'cold'
  end

  def company?
    contact_type == 'company'
  end

  # Soma dos produtos vinculados (quantidade x preço da época do vínculo).
  def products_total_cents
    deal_products.sum { |deal_product| deal_product.line_total_cents }
  end

  # LTV por contato: soma dos valores dos negócios ganhos. Os 20 maiores,
  # com quantos negócios ganhos cada um tem.
  def self.lifetime_value_by_contact(account, limit: 20, assignee_id: nil)
    scope = won.where(account: account)
    scope = scope.where(assignee_id: assignee_id) if assignee_id
    scope
       .joins(:contact)
       .group('contacts.id', 'contacts.name')
       .order(Arel.sql('SUM(deals.amount_in_cents) DESC'))
       .limit(limit)
       .pluck(
         'contacts.id', 'contacts.name',
         Arel.sql('SUM(deals.amount_in_cents)'), Arel.sql('COUNT(deals.id)')
       )
       .map do |(contact_id, name, total_cents, won_count)|
      {
        contact_id: contact_id, name: name,
        total_in_cents: total_cents.to_i, won_count: won_count.to_i
      }
    end
  end

  private

  # No modo soma, o valor do negócio é sempre a soma dos produtos; o campo
  # valor fica só leitura na tela. No modo manual nada muda.
  def sync_amount_from_products
    self.amount_in_cents = products_total_cents
  end

  def assign_pipeline_and_stage
    self.pipeline = stage.pipeline if pipeline.blank? && stage.present?
    self.stage = pipeline.stages.ordered.first if stage.blank? && pipeline.present?
  end

  def assign_contact_from_conversation
    return if contact.present? || conversation.blank?

    self.contact = conversation.contact
  end

  def assign_position
    return if position_changed? || stage.blank?

    self.position = (stage.deals.maximum(:position) || 0) + 1
  end

  def stage_belongs_to_pipeline
    return if stage.blank? || pipeline.blank?
    return if stage.pipeline_id == pipeline.id

    errors.add(:stage, 'must belong to the pipeline')
  end

  def records_belong_to_account
    [contact, conversation, stage, pipeline].compact.each do |record|
      next if record.account_id == account_id

      errors.add(:base, 'all records must belong to the account')
      break
    end
  end

  def track_status_change
    return unless status_changed?

    self.won_at = won? ? Time.current : nil
    self.lost_at = lost? ? Time.current : nil
    self.lost_reason = '' if open? || won?
  end

  def saved_change_to_stage_id_or_status?
    saved_change_to_stage_id? || saved_change_to_status?
  end

  # A automação nunca pode quebrar a movimentação: o sender engole os erros
  # e retorna false, então aqui só disparamos.
  def trigger_stage_automation
    return if skip_automations

    Kanban::StageAutomationSender.new(self).send_move_message
  end

  # Regras de automação do funil + pontuação do lead. O runner tem uma
  # trava contra recursão: quando uma ação da regra move o card ou muda o
  # status, estes callbacks disparam de novo, mas o runner não reavalia
  # as regras dentro da mesma execução.
  def trigger_pipeline_automations_on_create
    return if skip_automations || Kanban::PipelineAutomationRunner.running?

    Kanban::PipelineAutomationRunner.new(deal: self, trigger: 'deal_created').perform
    Kanban::LeadScorer.new(self).recalculate!
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: account).capture_exception
  end

  def trigger_pipeline_automations_on_update
    return if skip_automations || Kanban::PipelineAutomationRunner.running?

    if saved_change_to_stage_id?
      Kanban::PipelineAutomationRunner.new(
        deal: self, trigger: 'deal_moved_to_stage', context: { stage_id: stage_id }
      ).perform
    end
    if saved_change_to_status?
      Kanban::PipelineAutomationRunner.new(
        deal: self, trigger: 'deal_status_changed', context: { status: status }
      ).perform
    end
    %w[amount_in_cents priority_level assignee_id].each do |field|
      next unless saved_change_to_attribute?(field)

      previous_value, current_value = saved_change_to_attribute(field)
      Kanban::PipelineAutomationRunner.new(
        deal: self, trigger: 'field_changed',
        context: { field: field, previous_value: previous_value, current_value: current_value }
      ).perform
    end
    if saved_change_to_stage_id? || saved_change_to_status? || saved_change_to_attribute?('amount_in_cents') ||
       saved_change_to_attribute?('priority_level') || saved_change_to_attribute?('assignee_id') ||
       saved_change_to_attribute?('custom_attributes')
      Kanban::LeadScorer.new(self).recalculate!
    end
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: account).capture_exception
  end

  def record_history_event
    kind = if saved_change_to_status?
             { 'won' => 'deal_won', 'lost' => 'deal_lost', 'open' => 'deal_reopened' }[status]
           else
             'deal_stage_change'
           end
    from_stage_id = saved_change_to_stage_id&.first
    from_stage = from_stage_id && Stage.find_by(id: from_stage_id)
    title = if saved_change_to_status?
              I18n.t("deals.history.status_#{status}", default: "Deal #{status}")
            elsif from_stage
              I18n.t(
                'deals.history.stage_change_from_to',
                from: from_stage.name,
                to: stage.name,
                default: "Moved from #{from_stage.name} to #{stage.name}"
              )
            else
              I18n.t('deals.history.stage_change', stage: stage.name, default: "Moved to #{stage.name}")
            end
    events.create!(
      account: account,
      contact: contact,
      kind: kind,
      title: title,
      # Ids das etapas em JSON para os relatórios contarem entradas por
      # etapa com fidelidade daqui para frente; o título continua sendo
      # o texto que a gaveta mostra. O histórico antigo só tem o título.
      content: { from_stage_id: from_stage_id, to_stage_id: stage_id, status: status }.to_json
    )
  end
end
