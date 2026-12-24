# Varredura periódica (config/schedule.yml, a cada minuto) das respostas
# de caixa TikTok Lite presas em "enviando" sem confirmação da ponte.
#
# O timeout por mensagem (BridgeDeliveryTimeoutJob, imagem 34) só cobre
# mensagem criada depois dele — e some se o job agendado se perder.
# Esta varredura pega TODAS as presas há mais de 60s, inclusive as
# antigas anteriores à 34, e marca a mesma falha visível com motivo e
# botão de tentar de novo. Sem confirmação, nunca é dada como enviada.
#
# O prazo conta da última mexida na mensagem (updated_at): o "tentar de
# novo" atualiza a mensagem ao redisparar para a ponte, então ganha um
# prazo novo de 60s e não é atropelado pela varredura.
#
# Só caixa TikTok Lite. WhatsApp e canais que confirmam por outro
# caminho não são tocados.
class Messages::BridgeStuckMessagesSweepJob < ApplicationJob
  queue_as :scheduled_jobs

  BATCH_LIMIT = 500

  def perform
    inbox_ids = Inbox.includes(:channel).select(&:tiktok_lite?).map(&:id)
    return if inbox_ids.empty?

    stuck_messages(inbox_ids).find_each do |message|
      # Recarrega e reconfere: a ponte pode ter confirmado entre a
      # consulta e agora.
      message.reload
      next if message.delivered? || message.read? || message.failed?
      next if message.source_id.present?
      next if message.updated_at > Messages::BridgeDeliveryTimeoutJob::TIMEOUT.ago

      Messages::StatusUpdateService.new(
        message, 'failed', Messages::BridgeDeliveryTimeoutJob::FAILURE_REASON
      ).perform
    end
  end

  private

  def stuck_messages(inbox_ids)
    Message
      .where(inbox_id: inbox_ids, message_type: :outgoing, private: false)
      .where(status: %i[progress sent])
      .where(source_id: [nil, ''])
      .where('messages.updated_at < ?', Messages::BridgeDeliveryTimeoutJob::TIMEOUT.ago)
      .limit(BATCH_LIMIT)
  end
end
