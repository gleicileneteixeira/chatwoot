# Liga um registro nosso (tarefa Event ou Contact) ao id dele no Google,
# para sincronizar dos dois lados sem duplicar.
class GoogleSyncLink < ApplicationRecord
  belongs_to :google_connection

  validates :syncable_type, :google_id, presence: true
  validates :syncable_id, uniqueness: { scope: %i[google_connection_id syncable_type] }
end
