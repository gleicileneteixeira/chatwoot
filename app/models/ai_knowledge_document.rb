class AiKnowledgeDocument < ApplicationRecord
  belongs_to :account
  belongs_to :ai_rescue_config
  has_one_attached :file

  validates :name, presence: true
  validates :source_type, inclusion: { in: %w[upload sheets] }

  def refresh!
    text = if source_type == 'sheets'
             AiHub::KnowledgeExtractor.from_sheets(source_url)
           else
             raise 'Arquivo não anexado' unless file.attached?

             AiHub::KnowledgeExtractor.from_upload(file)
           end
    raise 'Não consegui ler texto deste documento' if text.to_s.strip.blank?

    update!(content: text.truncate(500_000), status: 'ready', error: nil)
  rescue StandardError => e
    update!(status: 'error', error: e.message.truncate(500))
    raise
  end
end
