module Campaigns
  # Creates one campaign_log per audience lead (batched insert, no N+1).
  # Invalid phones and duplicates inside the campaign become skipped rows so
  # they stay visible in the log instead of vanishing. Existing contacts are
  # linked by phone; new contacts are created by the sending job and linked
  # then, so importing a big spreadsheet never duplicates a contact.
  class LeadLogBuilder
    BATCH_SIZE = 500

    def initialize(campaign:)
      @campaign = campaign
    end

    # entries: array of hashes with name/phone_number/variables (string or
    # symbol keys). Returns the campaign_logs matching the valid entries,
    # keyed by phone_number.
    def perform(entries)
      entries = Array(entries).select { |entry| entry.is_a?(Hash) }
      return {} if entries.empty?

      existing_phones = @campaign.campaign_logs.where.not(phone_number: nil).pluck(:phone_number).to_set
      contact_ids = contact_ids_by_phone(entries)
      seen = {}
      rows = entries.filter_map do |entry|
        phone = SpreadsheetImportService.normalize_phone(entry[:phone_number] || entry['phone_number'])
        next if phone.present? && existing_phones.include?(phone)

        status, reason = classify(phone, seen)
        seen[phone] = true if phone.present?
        {
          campaign_id: @campaign.id, contact_id: phone.present? ? contact_ids[phone] : nil,
          name: (entry[:name] || entry['name']).to_s.presence, phone_number: phone,
          status: status, reason: reason,
          variables: entry[:variables] || entry['variables'] || {},
          created_at: Time.current, updated_at: Time.current
        }
      end
      rows.each_slice(BATCH_SIZE) { |slice| CampaignLog.insert_all(slice) } # rubocop:disable Rails/SkipsModelValidations
      @campaign.campaign_logs.pending.where.not(phone_number: nil).index_by(&:phone_number)
    end

    private

    def classify(phone, seen)
      return %w[skipped invalid_phone] if phone.blank?
      return %w[skipped duplicate_phone] if seen[phone]

      ['pending', nil]
    end

    def contact_ids_by_phone(entries)
      phones = entries.filter_map do |entry|
        SpreadsheetImportService.normalize_phone(entry[:phone_number] || entry['phone_number'])
      end.uniq
      return {} if phones.empty?

      @campaign.account.contacts.where(phone_number: phones).pluck(:phone_number, :id).to_h
    end
  end
end
