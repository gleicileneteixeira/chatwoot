module AccountBackup
  # Gera o arquivo de backup da conta (JSON com formato/versão identificados).
  # Inclui negócios, contatos, metadados das conversas e as configurações
  # nossas (funis, etapas, campos, automações, fluxos, etiquetas etc.).
  # Nunca inclui segredos: chaves de API, tokens e senhas ficam fora, e as
  # conversas vão só como metadados (sem o conteúdo das mensagens).
  class Exporter
    FORMAT = 'viperchat-account-backup'.freeze
    VERSION = 1
    SECRET_KEY_PATTERN = /token|secret|password|api[_-]?key|credential/i

    # Coleções simples: nome no arquivo => associação da conta.
    COLLECTIONS = {
      'contacts' => :contacts,
      'labels' => :labels,
      'teams' => :teams,
      'canned_responses' => :canned_responses,
      'macros' => :macros,
      'automation_rules' => :automation_rules,
      'pipelines' => :pipelines,
      'stages' => :stages,
      'deal_custom_field_definitions' => :deal_custom_field_definitions,
      'deals' => :deals,
      'events' => :events
    }.freeze

    def initialize(account)
      @account = account
    end

    def generate
      JSON.generate(payload)
    end

    def payload
      data = COLLECTIONS.transform_values { |association| dump(@account.public_send(association)) }
      data['pipeline_automations'] = dump(PipelineAutomation.where(account_id: @account.id))
      data['lead_scoring_rules'] = dump(LeadScoringRule.where(account_id: @account.id))
      data['products'] = dump(Product.where(account_id: @account.id))
      inbox_names = @account.inboxes.pluck(:id, :name).to_h
      data['conversation_flows'] = dump(ConversationFlow.where(account_id: @account.id)).map do |row|
        row.merge('inbox_name' => inbox_names[row['inbox_id']])
      end
      data['stage_automations'] = dump(StageAutomation.where(account_id: @account.id))
      data['deal_notes'] = dump(DealNote.where(deal_id: @account.deals.select(:id)))
      data['deal_products'] = dump(DealProduct.where(deal_id: @account.deals.select(:id)))
      flow_ids = ConversationFlow.where(account_id: @account.id).select(:id)
      data['conversation_flow_steps'] = dump(ConversationFlowStep.where(conversation_flow_id: flow_ids))
      data['conversations'] = conversation_metadata
      data['users'] = @account.account_users.includes(:user).map do |account_user|
        { 'source_id' => account_user.user_id, 'name' => account_user.user.name,
          'email' => account_user.user.email, 'role' => account_user.role }
      end

      {
        'format' => FORMAT,
        'version' => VERSION,
        'generated_at' => Time.current.iso8601,
        'account' => {
          'source_id' => @account.id,
          'name' => @account.name,
          'settings' => sanitized_settings
        },
        'counts' => data.transform_values(&:size),
        'data' => data
      }
    end

    private

    # Dump genérico: todos os atributos, menos a conta de origem. O id
    # original vai como source_id para a restauração remapear as ligações.
    def dump(scope)
      scope.find_each.map do |record|
        record.attributes.except('id', 'account_id').merge('source_id' => record.id)
      end
    end

    def conversation_metadata
      @account.conversations.includes(:inbox, :assignee).find_each.map do |conversation|
        {
          'source_id' => conversation.id,
          'display_id' => conversation.display_id,
          'status' => conversation.status,
          'priority' => conversation.priority,
          'inbox_name' => conversation.inbox&.name,
          'contact_source_id' => conversation.contact_id,
          'assignee_email' => conversation.assignee&.email,
          'created_at' => conversation.created_at&.iso8601,
          'first_reply_created_at' => conversation.first_reply_created_at&.iso8601,
          'last_activity_at' => conversation.last_activity_at&.iso8601,
          'custom_attributes' => conversation.custom_attributes,
          'additional_attributes' => conversation.additional_attributes
        }
      end
    end

    def sanitized_settings
      deep_sanitize(@account.settings || {})
    end

    def deep_sanitize(value)
      case value
      when Hash
        value.reject { |key, _| key.to_s.match?(SECRET_KEY_PATTERN) }
             .transform_values { |nested| deep_sanitize(nested) }
      when Array
        value.map { |nested| deep_sanitize(nested) }
      else
        value
      end
    end
  end
end
