require 'csv'

module Campaigns
  # Parses the CSV spreadsheet used to build a campaign audience and returns a
  # preview (nothing is created here): valid rows, per-line errors, duplicates
  # inside the file and how many phones already exist as contacts, so the
  # person sees exactly what will happen before creating the campaign.
  # Columns: nome/name and telefone/phone (aliases accepted); every other
  # column becomes a message variable usable as #coluna in the text.
  class SpreadsheetImportService
    MAX_ROWS = 5000
    NAME_HEADERS = %w[nome name contato contact].freeze
    PHONE_HEADERS = %w[telefone phone whatsapp celular numero número fone].freeze

    def initialize(account:, content:)
      @account = account
      @content = content.to_s.sub(/\A\uFEFF/, '')
    end

    def perform
      separator = @content.each_line.first.to_s.include?(';') ? ';' : ','
      table = CSV.parse(@content, headers: true, col_sep: separator, skip_blanks: true)
      headers = Array(table.headers).compact.map { |header| header.to_s.strip }
      name_header = headers.find { |header| NAME_HEADERS.include?(normalize(header)) }
      phone_header = headers.find { |header| PHONE_HEADERS.include?(normalize(header)) }
      return error_result('missing_phone_column') if phone_header.blank?
      return error_result('too_many_rows') if table.size > MAX_ROWS

      variable_headers = headers - [name_header, phone_header].compact
      rows = build_rows(table, name_header, phone_header, variable_headers)
      mark_existing_contacts(rows)
      summarize(rows, variable_headers)
    rescue CSV::MalformedCSVError
      error_result('malformed_csv')
    end

    # Normalizes to E.164-ish: keeps an explicit +, assumes Brazil (+55) for
    # 10/11-digit numbers without a country code. Returns nil when invalid.
    def self.normalize_phone(raw)
      digits = raw.to_s.gsub(/\D/, '')
      return nil if digits.blank?

      digits = "55#{digits}" if digits.length.between?(10, 11)
      phone = "+#{digits}"
      phone.match?(/\A\+[1-9]\d{7,14}\z/) ? phone : nil
    end

    private

    def build_rows(table, name_header, phone_header, variable_headers)
      seen = {}
      table.each_with_index.map do |csv_row, index|
        name = name_header ? csv_row[name_header].to_s.strip : ''
        phone = self.class.normalize_phone(csv_row[phone_header])
        errors = []
        errors << 'invalid_phone' if phone.blank?
        if phone.present? && seen[phone]
          errors << 'duplicate_phone'
        elsif phone.present?
          seen[phone] = true
        end
        {
          line: index + 2, name: name, phone_number: phone,
          variables: variable_headers.to_h { |header| [variable_key(header), csv_row[header].to_s.strip] }.reject { |_, v| v.blank? },
          existing_contact: false, errors: errors
        }
      end
    end

    def mark_existing_contacts(rows)
      phones = rows.filter_map { |row| row[:phone_number] if row[:errors].empty? }.uniq
      return if phones.empty?

      existing = @account.contacts.where(phone_number: phones).pluck(:phone_number).to_set
      rows.each { |row| row[:existing_contact] = existing.include?(row[:phone_number]) }
    end

    def summarize(rows, variable_headers)
      valid = rows.select { |row| row[:errors].empty? }
      {
        error: nil,
        total: rows.size,
        valid_count: valid.size,
        error_count: rows.count { |row| row[:errors].include?('invalid_phone') },
        duplicate_count: rows.count { |row| row[:errors].include?('duplicate_phone') },
        existing_count: valid.count { |row| row[:existing_contact] },
        new_count: valid.count { |row| !row[:existing_contact] },
        variables: variable_headers.map { |header| variable_key(header) },
        rows: rows
      }
    end

    def error_result(code)
      { error: code, total: 0, valid_count: 0, error_count: 0, duplicate_count: 0,
        existing_count: 0, new_count: 0, variables: [], rows: [] }
    end

    def normalize(header)
      header.to_s.strip.downcase
    end

    def variable_key(header)
      normalize(header).gsub(/[^a-z0-9_]+/, '_').gsub(/\A_+|_+\z/, '')
    end
  end
end
