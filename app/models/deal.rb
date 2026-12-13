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
  has_many :deal_participants, dependent: :destroy
  has_many :participants, through: :deal_participants, source: :user
  has_many :deal_contacts, dependent: :destroy
  has_many :additional_contacts, through: :deal_contacts, source: :contact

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
  before_validation :assign_position_on_stage_change, on: :update
  before_save :track_status_change
  before_save :sync_amount_from_products, if: -> { value_mode == 'products_sum' }
  after_update_commit :record_history_event, if: :saved_change_to_stage_id_or_status?
  after_update_commit :trigger_stage_automation, if: :saved_change_to_stage_id?
  after_create_commit :trigger_pipeline_automations_on_create
  after_update_commit :trigger_pipeline_automations_on_update
  after_create_commit :dispatch_deal_created_webhook
  after_update_commit :remove_assignee_from_participants, if: :saved_change_to_assignee_id?
  after_update_commit :remove_primary_from_additional_contacts, if: :saved_change_to_contact_id?
  after_update_commit :dispatch_deal_updated_webhooks

  scope :ordered, -> { order(:position) }

  # Trava para importação em massa (CSV) e restauração de backup: dentro
  # do bloco, nenhum webhook de negócio é disparado, para não inundar a
  # integração (ex.: n8n) com centenas de avisos de uma vez.
  def self.suppress_webhooks
    previous = Thread.current[:deal_webhooks_suppressed]
    Thread.current[:deal_webhooks_suppressed] = true
    yield
  ensure
    Thread.current[:deal_webhooks_suppressed] = previous
  end

  def self.webhooks_suppressed?
    Thread.current[:deal_webhooks_suppressed] == true
  end

  # Payload dos webhooks de negócio (Integrações → Webhook), no mesmo
  # espírito dos demais: conta + entidade + vínculos, pronto para o n8n.
  def webhook_data
    {
      account: account.webhook_data,
      deal: {
        id: id,
        name: name,
        amount_in_cents: amount_in_cents,
        amount: amount_in_cents / 100.0,
        status: status,
        priority_level: priority_level,
        source: source,
        contact_type: contact_type,
        value_mode: value_mode,
        lost_reason: lost_reason,
        custom_attributes: custom_attributes,
        pipeline: { id: pipeline_id, name: pipeline&.name },
        stage: { id: stage_id, name: stage&.name },
        assignee: assignee&.webhook_data,
        participants: participants.map(&:webhook_data),
        additional_contacts: additional_contacts.map { |additional| additional.webhook_data.except(:account) },
        creator: creator&.webhook_data,
        contact_id: contact_id,
        conversation_id: conversation_id,
        won_at: won_at,
        lost_at: lost_at,
        created_at: created_at,
        updated_at: updated_at
      },
      contact: contact&.webhook_data&.except(:account),
      conversation: conversation && {
        id: conversation.id,
        display_id: conversation.display_id,
        inbox_id: conversation.inbox_id,
        status: conversation.status
      }
    }
  end

  # Quem responde pelo negócio: responsável principal (ou o criador,
  # quando não há responsável) + participantes adicionais, sem repetir.
  # Avisos e a visão "só meus" usam esta lista; métricas e ranking
  # continuam contando só pelo principal, para não duplicar número.
  def responsible_users
    ([assignee || creator] + participants.to_a).compact.uniq { |user| user.id }
  end

  # Negócios visíveis para o atendente na visão "só meus": principal ou
  # participante. Sem participantes, equivale ao responsável de antes.
  scope :visible_to_user, lambda { |user|
    left_joins(:deal_participants)
      .where('deals.assignee_id = :user_id OR (deals.assignee_id IS NULL AND deals.creator_id = :user_id) OR deal_participants.user_id = :user_id',
             user_id: user.id)
      .distinct
  }

  # Todos os contatos do negócio: principal primeiro, adicionais
  # depois, sem repetir. A conversa vinculada e a linha do tempo
  # continuam sendo só as do principal.
  def all_contacts
    ([contact] + additional_contacts.to_a).compact.uniq { |item| item.id }
  end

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

  # Quem vira responsável principal sai dos participantes, para não
  # aparecer duplicado no card nem receber aviso dobrado.
  def remove_assignee_from_participants
    deal_participants.where(user_id: assignee_id).destroy_all if assignee_id.present?
  end

  # Quem vira contato principal sai dos adicionais, para não aparecer
  # duplicado no card nem no webhook.
  def remove_primary_from_additional_contacts
    deal_contacts.where(contact_id: contact_id).destroy_all if contact_id.present?
  end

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

  # Regra da fila: negócio que muda de etapa sem posição definida cai no
  # fim da fila da etapa nova, sem passar na frente de quem já esperava.
  # Vale para gaveta, automação e fluxo; o arrastar entre colunas já
  # manda a posição do fim, e arrastar dentro da coluna manda a posição
  # escolhida, então nenhum dos dois é sobrescrito aqui.
  def assign_position_on_stage_change
    return unless stage_id_changed?
    return if position_changed? || stage.blank?

    self.position = (stage.deals.where.not(id: id).maximum(:position) || 0) + 1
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
    ConversationFlows::TriggerService.deal_event(self, 'deal_created')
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
      ConversationFlows::TriggerService.deal_event(self, 'deal_moved_to_stage')
    end
    if saved_change_to_status?
      Kanban::PipelineAutomationRunner.new(
        deal: self, trigger: 'deal_status_changed', context: { status: status }
      ).perform
      ConversationFlows::TriggerService.deal_event(self, 'deal_won') if won?
      ConversationFlows::TriggerService.deal_event(self, 'deal_lost') if lost?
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

  # Webhooks de integração (deal_created etc.). Reordenar o card na mesma
  # coluna (só position) não avisa: é ruído para quem recebe.
  WEBHOOK_IGNORED_CHANGES = %w[position updated_at].freeze

  def dispatch_deal_created_webhook
    dispatch_deal_webhook(Events::Types::DEAL_CREATED)
  end

  def dispatch_deal_updated_webhooks
    changed = saved_changes.except(*WEBHOOK_IGNORED_CHANGES)
    return if changed.blank?

    dispatch_deal_webhook(Events::Types::DEAL_UPDATED, changed_attributes: changed)
    if saved_change_to_stage_id?
      previous_stage_id = saved_change_to_stage_id.first
      previous_stage = previous_stage_id && Stage.find_by(id: previous_stage_id)
      dispatch_deal_webhook(
        Events::Types::DEAL_STAGE_CHANGED,
        changed_attributes: changed,
        previous_stage: previous_stage && { id: previous_stage.id, name: previous_stage.name }
      )
    end
    return unless saved_change_to_status?

    dispatch_deal_webhook(Events::Types::DEAL_WON, changed_attributes: changed) if won?
    dispatch_deal_webhook(Events::Types::DEAL_LOST, changed_attributes: changed) if lost?
  end

  def dispatch_deal_webhook(event_name, changed_attributes: nil, previous_stage: nil)
    return if self.class.webhooks_suppressed?

    Rails.configuration.dispatcher.dispatch(
      event_name, Time.zone.now,
      deal: self, changed_attributes: changed_attributes, previous_stage: previous_stage
    )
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
