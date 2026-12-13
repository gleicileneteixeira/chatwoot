# Per-lead delivery log for spreadsheet/windowed campaigns: one row per lead,
# updated by the sending job (pending -> sent/failed/skipped, with the reason
# and the time of the first message that went out).
class CampaignLog < ApplicationRecord
  belongs_to :campaign
  belongs_to :contact, optional: true

  enum status: { pending: 'pending', sent: 'sent', failed: 'failed', skipped: 'skipped' }

  validates :status, presence: true

  scope :terminal, -> { where(status: %w[sent failed skipped]) }
end
