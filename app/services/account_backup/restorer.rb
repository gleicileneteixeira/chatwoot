module AccountBackup
  # Restaura um arquivo gerado pelo Exporter MESCLANDO com o que já existe:
  # nunca apaga nada e nunca sobrescreve em silêncio. Registros com chave
  # natural igual (nome do funil, e-mail/telefone do contato etc.) são
  # reaproveitados; negócios idênticos são pulados no modo mesclar.
  # Metadados de conversas não são restaurados (conversa pertence a uma
  # caixa/canal; recriá-la aqui criaria conversa falsa).
  class Restorer
    class InvalidBackup < StandardError; end

    def self.parse(content)
      parsed = JSON.parse(content)
      raise InvalidBackup, 'format' unless parsed.is_a?(Hash) && parsed['format'] == Exporter::FORMAT
      raise InvalidBackup, 'version' unless parsed['version'].to_i == Exporter::VERSION
      raise InvalidBackup, 'data' unless parsed['data'].is_a?(Hash)

      parsed
    rescue JSON::ParserError
      raise InvalidBackup, 'json'
    end

    def self.preview(content)
      parsed = parse(content)
      {
        format: parsed['format'],
        version: parsed['version'],
        generated_at: parsed['generated_at'],
        account_name: parsed.dig('account', 'name'),
        counts: parsed['data'].transform_values { |rows| rows.is_a?(Array) ? rows.size : 0 }
      }
    end

    def initialize(account, content, user: nil)
      @account = account
      @user = user
      @parsed = self.class.parse(content)
      @data = @parsed['data']
      @result = Hash.new { |hash, key| hash[key] = { 'created' => 0, 'skipped' => 0, 'failed' => 0 } }
      @maps = Hash.new { |hash, key| hash[key] = {} }
    end

    def restore!
      ActiveRecord::Base.transaction do
        map_users
        restore_contacts
        restore_simple('labels', Label) { |row| @account.labels.find_by(title: row['title']) }
        restore_simple('teams', Team) { |row| @account.teams.find_by(name: row['name']) }
        restore_simple('canned_responses', CannedResponse) { |row| @account.canned_responses.find_by(short_code: row['short_code']) }
        restore_simple('macros', Macro) { |row| @account.macros.find_by(name: row['name']) }
        restore_simple('automation_rules', AutomationRule) do |row|
          @account.automation_rules.find_by(name: row['name'], event_name: row['event_name'])
        end
        restore_simple('products', Product) { |row| Product.where(account_id: @account.id).find_by(name: row['name']) }
        restore_pipelines_and_children
        # Restauração não dispara webhook de negócio/tarefa para fora.
        Deal.suppress_webhooks do
          restore_deals
          restore_deal_children
          restore_events
        end
        restore_flows
        restore_settings
        @result['conversations']['skipped'] = rows('conversations').size
      end
      @result
    end

    private

    def rows(key)
      value = @data[key]
      value.is_a?(Array) ? value.select { |row| row.is_a?(Hash) } : []
    end

    def map_users
      emails = rows('users').to_h { |row| [row['source_id'], row['email'].to_s.downcase] }
      @account.account_users.includes(:user).each do |account_user|
        source_id = emails.key(account_user.user.email.to_s.downcase)
        @maps['users'][source_id] = account_user.user_id if source_id
      end
    end

    def restore_contacts
      rows('contacts').each do |row|
        existing = find_contact(row)
        if existing
          @maps['contacts'][row['source_id']] = existing.id
          @result['contacts']['skipped'] += 1
        else
          record = build(Contact, row, 'company_id' => nil)
          save_record('contacts', record) { @maps['contacts'][row['source_id']] = record.id }
        end
      end
    end

    def find_contact(row)
      scope = @account.contacts
      return scope.where('lower(email) = ?', row['email'].downcase).first if row['email'].present?
      return scope.find_by(phone_number: row['phone_number']) if row['phone_number'].present?
      return scope.find_by(identifier: row['identifier']) if row['identifier'].present?

      nil
    end

    def restore_simple(key, model)
      rows(key).each do |row|
        existing = yield(row)
        if existing
          @maps[key][row['source_id']] = existing.id
          @result[key]['skipped'] += 1
        else
          record = build(model, row)
          save_record(key, record) { @maps[key][row['source_id']] = record.id }
        end
      end
    end

    def restore_pipelines_and_children
      restore_simple('pipelines', Pipeline) { |row| @account.pipelines.find_by(name: row['name']) }

      rows('stages').each do |row|
        pipeline_id = @maps['pipelines'][row['pipeline_id']]
        next count_failed('stages') unless pipeline_id

        existing = Stage.where(account_id: @account.id, pipeline_id: pipeline_id).find_by(name: row['name'])
        if existing
          @maps['stages'][row['source_id']] = existing.id
          @result['stages']['skipped'] += 1
        else
          record = build(Stage, row, 'pipeline_id' => pipeline_id)
          save_record('stages', record) { @maps['stages'][row['source_id']] = record.id }
        end
      end

      restore_pipeline_child('deal_custom_field_definitions', DealCustomFieldDefinition)
      restore_pipeline_child('pipeline_automations', PipelineAutomation)
      restore_pipeline_child('lead_scoring_rules', LeadScoringRule)

      rows('stage_automations').each do |row|
        stage_id = @maps['stages'][row['stage_id']]
        next count_failed('stage_automations') unless stage_id

        if StageAutomation.exists?(account_id: @account.id, stage_id: stage_id)
          @result['stage_automations']['skipped'] += 1
        else
          save_record('stage_automations', build(StageAutomation, row, 'stage_id' => stage_id))
        end
      end
    end

    def restore_pipeline_child(key, model)
      rows(key).each do |row|
        pipeline_id = @maps['pipelines'][row['pipeline_id']]
        next count_failed(key) unless pipeline_id

        existing = model.where(account_id: @account.id, pipeline_id: pipeline_id).find_by(name: row['name'])
        if existing
          @maps[key][row['source_id']] = existing.id
          @result[key]['skipped'] += 1
        else
          record = build(model, row, 'pipeline_id' => pipeline_id)
          save_record(key, record) { @maps[key][row['source_id']] = record.id }
        end
      end
    end

    def restore_deals
      rows('deals').each do |row|
        contact_id = @maps['contacts'][row['contact_id']]
        pipeline_id = @maps['pipelines'][row['pipeline_id']]
        stage_id = @maps['stages'][row['stage_id']]
        next count_failed('deals') unless contact_id && pipeline_id && stage_id

        duplicate = Deal.where(account_id: @account.id, contact_id: contact_id, pipeline_id: pipeline_id,
                               stage_id: stage_id, name: row['name'], amount_in_cents: row['amount_in_cents']).exists?
        if duplicate
          @result['deals']['skipped'] += 1
          next
        end

        record = build(Deal, row,
                       'contact_id' => contact_id, 'pipeline_id' => pipeline_id, 'stage_id' => stage_id,
                       'conversation_id' => nil,
                       'creator_id' => @maps['users'][row['creator_id']],
                       'assignee_id' => @maps['users'][row['assignee_id']])
        record.skip_automations = true
        save_record('deals', record) { @maps['deals'][row['source_id']] = record.id }
      end
    end

    # Notas e produtos só entram junto de negócio recém-criado, para não
    # duplicar histórico ao restaurar por cima da mesma conta.
    def restore_deal_children
      rows('deal_notes').each do |row|
        deal_id = @maps['deals'][row['deal_id']]
        next @result['deal_notes']['skipped'] += 1 unless deal_id

        record = build(DealNote, row, 'deal_id' => deal_id, 'user_id' => @maps['users'][row['user_id']] || @user&.id)
        save_record('deal_notes', record)
      end

      rows('deal_products').each do |row|
        deal_id = @maps['deals'][row['deal_id']]
        product_id = @maps['products'][row['product_id']]
        next @result['deal_products']['skipped'] += 1 unless deal_id && product_id

        save_record('deal_products', build(DealProduct, row, 'deal_id' => deal_id, 'product_id' => product_id))
      end
    end

    def restore_events
      rows('events').each do |row|
        contact_id = @maps['contacts'][row['contact_id']]
        next count_failed('events') unless contact_id

        deal_id = row['deal_id'] ? @maps['deals'][row['deal_id']] : nil
        next @result['events']['skipped'] += 1 if row['deal_id'] && deal_id.nil?

        duplicate = Event.where(account_id: @account.id, contact_id: contact_id, deal_id: deal_id,
                                title: row['title'], scheduled_at: row['scheduled_at']).exists?
        if duplicate
          @result['events']['skipped'] += 1
        else
          save_record('events', build(Event, row, 'contact_id' => contact_id, 'deal_id' => deal_id))
        end
      end
    end

    def restore_flows
      created_flow_ids = []
      rows('conversation_flows').each do |row|
        existing = ConversationFlow.where(account_id: @account.id).find_by(name: row['name'])
        if existing
          @maps['conversation_flows'][row['source_id']] = existing.id
          @result['conversation_flows']['skipped'] += 1
        else
          inbox_id = row['inbox_id'] ? @account.inboxes.find_by(name: row['inbox_name'])&.id : nil
          record = build(ConversationFlow, row, 'inbox_id' => inbox_id)
          save_record('conversation_flows', record) do
            @maps['conversation_flows'][row['source_id']] = record.id
            created_flow_ids << record.id
          end
        end
      end

      created_steps = {}
      rows('conversation_flow_steps').each do |row|
        flow_id = @maps['conversation_flows'][row['conversation_flow_id']]
        next count_failed('conversation_flow_steps') unless flow_id
        next @result['conversation_flow_steps']['skipped'] += 1 unless created_flow_ids.include?(flow_id)

        record = build(ConversationFlowStep, row,
                       'conversation_flow_id' => flow_id, 'next_step_id' => nil,
                       'true_step_id' => nil, 'false_step_id' => nil)
        save_record('conversation_flow_steps', record) { created_steps[row['source_id']] = record }
      end

      rows('conversation_flow_steps').each do |row|
        record = created_steps[row['source_id']]
        next unless record

        record.update_columns( # rubocop:disable Rails/SkipsModelValidations
          next_step_id: created_steps[row['next_step_id']]&.id,
          true_step_id: created_steps[row['true_step_id']]&.id,
          false_step_id: created_steps[row['false_step_id']]&.id
        )
      end
    end

    # Configurações: só preenche o que falta, nunca troca o que já existe.
    def restore_settings
      incoming = @parsed.dig('account', 'settings')
      return unless incoming.is_a?(Hash)

      current = @account.settings || {}
      missing = incoming.reject { |key, _| current.key?(key) }
      return if missing.empty?

      @account.update!(settings: current.merge(missing))
      @result['settings']['created'] += missing.size
    end

    # Monta o registro só com colunas que existem hoje; ligações não
    # remapeadas viram nil em vez de apontar para registro de outra conta.
    def build(model, row, overrides = {})
      attrs = row.slice(*(model.column_names - %w[id account_id created_at updated_at]))
      attrs.each_key { |key| attrs[key] = nil if key.end_with?('_id') }
      attrs.merge!(overrides)
      attrs['account_id'] = @account.id if model.column_names.include?('account_id')
      model.new(attrs)
    end

    def save_record(key, record)
      saved = false
      ActiveRecord::Base.transaction(requires_new: true) { saved = record.save }
      if saved
        @result[key]['created'] += 1
        yield if block_given?
      else
        count_failed(key)
      end
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::InvalidForeignKey
      count_failed(key)
    end

    def count_failed(key)
      @result[key]['failed'] += 1
      nil
    end
  end
end
