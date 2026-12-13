class AiRescueLog < ApplicationRecord
  belongs_to :account
  belongs_to :ai_rescue_config
  belongs_to :conversation

  validates :status, inclusion: { in: %w[answered fallback skipped error] }
end
