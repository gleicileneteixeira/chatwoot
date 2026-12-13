# Biblioteca de mídia reutilizável dos fluxos: áudio já gravado e
# imagem já pronta, sobem uma vez e qualquer bloco de envio escolhe.
class FlowMedia < ApplicationRecord
  belongs_to :account
  has_one_attached :file

  KINDS = %w[audio image file].freeze

  validates :name, presence: true
  validates :kind, inclusion: { in: KINDS }
  validate :file_attached

  scope :ordered, -> { order(:kind, :name) }

  def self.kind_for(content_type)
    return 'audio' if content_type.to_s.start_with?('audio/')
    return 'image' if content_type.to_s.start_with?('image/')

    'file'
  end

  private

  def file_attached
    errors.add(:file, 'é obrigatório') unless file.attached?
  end
end
