require 'csv'

module Kanban
  # Importa negócios de um CSV para uma etapa do funil. Cada linha vira um
  # negócio; o contato é localizado por e-mail ou telefone e, se não existir,
  # é criado com o nome da planilha. Uma linha com erro não trava as outras:
  # o resultado diz quantas foram importadas e quais falharam e por quê.
  # Valores em reais, com vírgula ou ponto decimal, como na exportação.
  class DealCsvImporter
    Result = Struct.new(:imported, :failed, keyword_init: true)
    Failure = Struct.new(:row, :error, keyword_init: true)

    class ImportRowError < StandardError; end

    HEADER_ALIASES = {
      'titulo' => :name, 'title' => :name, 'negocio' => :name, 'negócio' => :name,
      'etapa' => :stage, 'stage' => :stage,
      'status' => :status,
      'valor (r$)' => :amount, 'valor' => :amount, 'amount' => :amount,
      'prioridade' => :priority, 'priority' => :priority,
      'responsavel' => :assignee, 'responsável' => :assignee, 'assignee' => :assignee,
      'contato' => :contact_name, 'contact' => :contact_name,
      'e-mail do contato' => :contact_email, 'email do contato' => :contact_email,
      'email' => :contact_email, 'e-mail' => :contact_email,
      'telefone do contato' => :contact_phone, 'telefone' => :contact_phone, 'phone' => :contact_phone,
      'conversa' => :conversation, 'conversation' => :conversation
    }.freeze

    STATUS_VALUES = {
      'aberto' => 'open', 'open' => 'open',
      'ganho' => 'won', 'won' => 'won',
      'perdido' => 'lost', 'lost' => 'lost'
    }.freeze

    PRIORITY_VALUES = {
      'sem prioridade' => 'none', 'none' => 'none',
      'baixa' => 'low', 'low' => 'low',
      'media' => 'medium', 'média' => 'medium', 'medium' => 'medium',
      'alta' => 'high', 'high' => 'high'
    }.freeze

    def initialize(account:, pipeline:, stage:, creator: nil)
      @account = account
      @pipeline = pipeline
      @stage = stage
      @creator = creator
    end

    def import(file)
      content = file.read.sub(/\A\uFEFF/, '')
      separator = content.each_line.first&.include?(';') ? ';' : ','
      table = CSV.parse(content, headers: true, col_sep: separator, skip_blanks: true)
      if table.headers.blank?
        error = I18n.t('deals.import.empty_file', default: 'arquivo vazio ou sem cabeçalho')
        return Result.new(imported: 0, failed: [Failure.new(row: 1, error: error)])
      end

      @column_map = column_map(table.headers)
      imported = 0
      failed = []
      # Importação em massa não dispara webhook de negócio (não inundar o n8n).
      Deal.suppress_webhooks do
        table.each_with_index do |csv_row, index|
          import_row(csv_row)
          imported += 1
        rescue ImportRowError => e
          failed << Failure.new(row: index + 2, error: e.message)
        end
      end
      Result.new(imported: imported, failed: failed)
    end

    private

    def column_map(headers)
      map = {}
      headers.each do |header|
        normalized = header.to_s.strip.downcase
        key = HEADER_ALIASES[normalized] || custom_field_key(normalized)
        map[header] = key if key
      end
      map
    end

    def custom_field_key(normalized)
      definition = @pipeline.deal_custom_field_definitions.find do |item|
        item.name.strip.downcase == normalized
      end
      definition && :"custom_field_#{definition.id}"
    end

    def row_values(csv_row)
      values = {}
      csv_row.headers.each do |header|
        key = @column_map[header]
        next unless key

        value = csv_row[header]
        values[key] = value.to_s.strip if value.present?
      end
      values
    end

    # Contato e negócio da linha nascem juntos: se o negócio falhar, o
    # contato criado para ele não fica órfão na conta.
    def import_row(csv_row)
      @account.transaction do
        values = row_values(csv_row)
        name = values[:name]
        raise ImportRowError, I18n.t('deals.import.missing_title', default: 'linha sem título') if name.blank?

        deal = @account.deals.new(
          name: name,
          pipeline: @pipeline,
          stage: resolve_stage(values[:stage]),
          contact: find_or_create_contact(values),
          status: resolve_status(values[:status]),
          priority_level: resolve_priority(values[:priority]),
          amount_in_cents: parse_amount(values[:amount]),
          assignee: resolve_assignee(values[:assignee]),
          creator: @creator,
          custom_attributes: custom_attributes(values)
        )
        deal.save!
      end
    rescue ActiveRecord::RecordInvalid => e
      raise ImportRowError, e.record.errors.full_messages.join(', ')
    end

    def find_or_create_contact(values)
      email = values[:contact_email]&.downcase
      phone = normalize_phone(values[:contact_phone])
      contact = @account.contacts.find_by(email: email) if email.present?
      contact ||= @account.contacts.find_by(phone_number: phone) if phone.present?
      return contact if contact

      if email.blank? && phone.blank?
        raise ImportRowError,
              I18n.t('deals.import.missing_contact', default: 'linha sem contato (informe e-mail ou telefone)')
      end

      name = values[:contact_name].presence || email&.split('@')&.first || phone
      @account.contacts.create!(name: name, email: email, phone_number: phone)
    end

    # Telefone da planilha raramente vem em E.164: tira a formatação e, se
    # for um número brasileiro com DDD (10 ou 11 dígitos), completa com +55.
    def normalize_phone(raw)
      return if raw.blank?

      digits = raw.gsub(/\D/, '')
      return if digits.blank?

      digits = "55#{digits}" if [10, 11].include?(digits.length) && !digits.start_with?('55')
      "+#{digits}"
    end

    def resolve_stage(name)
      return @stage if name.blank?

      found = @pipeline.stages.find { |stage| stage.name.strip.downcase == name.downcase }
      raise ImportRowError, I18n.t('deals.import.unknown_stage', default: "etapa não encontrada: #{name}") unless found

      found
    end

    def resolve_status(raw)
      return 'open' if raw.blank?

      status = STATUS_VALUES[raw.downcase]
      raise ImportRowError, I18n.t('deals.import.invalid_status', default: "status inválido: #{raw}") unless status

      status
    end

    def resolve_priority(raw)
      return 'none' if raw.blank?

      PRIORITY_VALUES[raw.downcase] || 'none'
    end

    def resolve_assignee(raw)
      return if raw.blank?

      @account.users.find { |user| user.name&.casecmp?(raw) || user.email&.casecmp?(raw) }
    end

    def parse_amount(raw)
      return 0 if raw.blank?

      cleaned = raw.gsub(/[R$\s]/, '')
      cleaned = cleaned.gsub('.', '').tr(',', '.') if cleaned.include?(',')
      value = Float(cleaned)
      raise ImportRowError, I18n.t('deals.import.invalid_amount', default: "valor inválido: #{raw}") if value.negative?

      (value * 100).round
    rescue ArgumentError
      raise ImportRowError, I18n.t('deals.import.invalid_amount', default: "valor inválido: #{raw}")
    end

    def custom_attributes(values)
      attributes = {}
      @pipeline.deal_custom_field_definitions.each do |definition|
        raw = values[:"custom_field_#{definition.id}"]
        next if raw.blank?

        attributes[definition.id.to_s] = cast_custom_value(definition, raw)
      end
      attributes
    end

    def cast_custom_value(definition, raw)
      case definition.field_type
      when 'currency' then parse_amount(raw).to_f / 100
      when 'number' then raw.include?(',') ? raw.tr(',', '.').to_f : raw.to_f
      when 'date' then parse_date(raw)
      else raw
      end
    end

    def parse_date(raw)
      return raw if raw.match?(/\A\d{4}-\d{2}-\d{2}\z/)

      Date.strptime(raw, '%d/%m/%Y').iso8601
    rescue Date::Error, ArgumentError
      raw
    end
  end
end
