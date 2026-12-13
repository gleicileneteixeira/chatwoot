# frozen_string_literal: true

module AiHub
  # Busca simples por palavras nos documentos da base: quebra em trechos
  # e devolve os mais relevantes para a pergunta, sem custo de embedding.
  class KnowledgeSearch
    CHUNK_SIZE = 900
    STOPWORDS = %w[a o e de do da dos das em no na nos nas um uma uns umas que para com por pelo pela se ao aos as os é].freeze

    def initialize(documents)
      @documents = documents
    end

    def chunks_for(query, limit: 6)
      terms = tokenize(query)
      scored = all_chunks.map do |chunk|
        words = tokenize(chunk[:text])
        score = terms.sum { |term| words.count(term) }
        chunk.merge(score: score)
      end
      relevant = scored.select { |chunk| chunk[:score].positive? }
                       .sort_by { |chunk| -chunk[:score] }.first(limit)
      relevant.map { |chunk| "[#{chunk[:name]}] #{chunk[:text]}" }
    end

    private

    def all_chunks
      @documents.flat_map do |document|
        document.content.to_s.scan(/.{1,#{CHUNK_SIZE}}(?:\s|\z)/m).map do |text|
          { name: document.name, text: text.strip }
        end
      end.reject { |chunk| chunk[:text].blank? }
    end

    def tokenize(text)
      text.to_s.downcase.scan(/[[:alnum:]]+/).reject { |w| STOPWORDS.include?(w) || w.length < 3 }
    end
  end
end
