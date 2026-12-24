# Caixa TikTok Lite entrega a resposta para a ponte por webhook e espera a
# ponte confirmar (status delivered/read ou source_id). Sem confirmação no
# prazo, a mensagem NÃO é dada como enviada: vira falha visível na bolha,
# com motivo em português e botão de tentar de novo. Nunca "Enviando" eterno.
class Messages::BridgeDeliveryTimeoutJob < ApplicationJob
  queue_as :high

  # 60s: tempo de sobra para a ponte postar e confirmar; curto o bastante
  # para a atendente não ficar esperando sem saber o que aconteceu.
  TIMEOUT = 60.seconds
  FAILURE_REASON = 'A ponte não confirmou a entrega. Toque para tentar de novo.'.freeze

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return if message.blank? || message.private? || !message.outgoing?
    return unless message.inbox&.tiktok_lite?
    # Confirmada (delivered/read ou source_id da ponte) ou já falha: nada a fazer.
    return if message.delivered? || message.read? || message.failed?
    return if message.source_id.present?

    Messages::StatusUpdateService.new(message, 'failed', FAILURE_REASON).perform
  end
end
