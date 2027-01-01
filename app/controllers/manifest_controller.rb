# Dynamic PWA manifest: name, colors and icons come from the installation
# branding config instead of the old static public/manifest.json, so a
# rebranded or brand-new installation does not ship Viper name/colors.
class ManifestController < ActionController::Base
  def show
    # Cor/nome podem mudar nas configurações; sem cache o atalho
    # instalado relê o manifest e acompanha a cor escolhida.
    response.headers['Cache-Control'] = 'no-cache'
    render json: {
      name: InstallationBranding.installation_name,
      short_name: InstallationBranding.installation_name,
      icons: icons,
      id: '/',
      start_url: '/',
      scope: '/',
      lang: 'pt-BR',
      display: 'standalone',
      background_color: InstallationBranding.background_color,
      theme_color: InstallationBranding.color
    }
  end

  private

  def icons
    favicon = InstallationBranding.favicon
    list = [
      { src: favicon, sizes: 'any', type: icon_type(favicon), purpose: 'any' },
      { src: favicon, sizes: 'any', type: icon_type(favicon), purpose: 'maskable' }
    ]
    # Android/launcher e o ícone pequeno da notificação preferem PNG:
    # sem estes, o aparelho caía nos PNGs antigos (logo "V" da marca
    # anterior) guardados em public/. Só na marca ATTO embutida; favicon
    # personalizado do white label continua mandando sozinho.
    if favicon == InstallationBranding::ATTO_FAVICON
      list << { src: '/android-icon-192x192.png?v=atto43', sizes: '192x192', type: 'image/png', purpose: 'any' }
      list << { src: '/favicon-512x512.png?v=atto43', sizes: '512x512', type: 'image/png', purpose: 'any' }
      list << { src: '/favicon-512x512.png?v=atto43', sizes: '512x512', type: 'image/png', purpose: 'maskable' }
    end
    list
  end

  def icon_type(path)
    case File.extname(path.to_s.split('?').first).downcase
    when '.svg' then 'image/svg+xml'
    when '.webp' then 'image/webp'
    when '.gif' then 'image/gif'
    when '.jpg', '.jpeg' then 'image/jpeg'
    else 'image/png'
    end
  end
end
