# Configuração da ponte do TikTok Lite compartilhada entre cadastro e
# login. A URL e o token podem vir da caixa (additional_attributes,
# preenchidos na criação) ou das variáveis da stack do Chatwoot
# (TIKTOK_BRIDGE_URL / TIKTOK_BRIDGE_STATUS_TOKEN) — assim uma caixa
# criada sem token passa a funcionar só colocando a variável na stack,
# sem precisar excluir e recriar a caixa. O valor do token nunca é
# devolvido para a tela; só dizemos se ele existe e de onde veio.
module TiktokLite::BridgeConfig
  def bridge_url
    value = additional_attributes['bridge_url'].presence || ENV.fetch('TIKTOK_BRIDGE_URL', nil)
    value.to_s.strip.delete_suffix('/')
  end

  def bridge_token
    value = additional_attributes['bridge_status_token'].presence || ENV.fetch('TIKTOK_BRIDGE_STATUS_TOKEN', nil)
    value.to_s.strip
  end

  # Endereço da página da ponte já com o token, para o botão
  # "Abrir página da ponte" da tela da caixa. Só é montado no clique
  # (endpoint próprio, admin) e nunca aparece em texto na tela, print
  # ou log: o navegador abre direto em nova guia.
  def bridge_page_url
    return nil unless bridge_configured?

    "#{bridge_url}/?token=#{URI.encode_www_form_component(bridge_token)}"
  end

  def bridge_configured?
    bridge_url.present? && bridge_token.present?
  end

  # Motivo simples, para a tela mostrar o próximo passo em vez de um
  # erro genérico: 'missing_bridge_url', 'missing_bridge_token' ou nil.
  def bridge_missing_reason
    return 'missing_bridge_url' if bridge_url.blank?
    return 'missing_bridge_token' if bridge_token.blank?

    nil
  end

  private

  def additional_attributes
    @channel&.additional_attributes.to_h
  end
end
