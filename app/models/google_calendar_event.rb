# Espelho local de um evento do Google Calendário.
class GoogleCalendarEvent < ApplicationRecord
  belongs_to :google_connection

  validates :google_id, :starts_at, presence: true
  validates :google_id, uniqueness: { scope: :google_connection_id }

  scope :upcoming, -> { where('starts_at >= ?', 1.day.ago).order(:starts_at) }
end
