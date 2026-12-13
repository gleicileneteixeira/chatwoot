# frozen_string_literal: true

class AiHub::RescueJob < ApplicationJob
  queue_as :scheduled_jobs

  # A cada minuto: caixas com IA de resgate ligada procuram conversa
  # esperando além do tempo configurado.
  def perform
    AiRescueConfig.enabled.find_each do |config|
      AiHub::RescueService.new(config).perform
    rescue StandardError => e
      Rails.logger.error("[ai-rescue] config=#{config.id} #{e.class}: #{e.message}")
    end
  end
end
