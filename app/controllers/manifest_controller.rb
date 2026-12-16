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
    return stock_viper_icons if InstallationBranding.stock_viper_icons?

    favicon = InstallationBranding.favicon
    [
      { src: favicon, sizes: 'any', type: icon_type(favicon), purpose: 'any' },
      { src: favicon, sizes: 'any', type: icon_type(favicon), purpose: 'maskable' }
    ]
  end

  def stock_viper_icons
    icons = [36, 48, 72, 96, 144].map do |size|
      { src: "/android-icon-#{size}x#{size}.png", sizes: "#{size}x#{size}", type: 'image/png' }
    end
    icons << { src: '/android-icon-192x192.png', sizes: '192x192', type: 'image/png', purpose: 'any' }
    # 512 any + maskable reaproveitando o PNG existente (sem binário novo);
    # o maskable não tem margem de segurança dedicada e pode cortar bordas
    # em alguns launchers Android.
    icons << { src: '/favicon-512x512.png', sizes: '512x512', type: 'image/png', purpose: 'any' }
    icons << { src: '/favicon-512x512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' }
    icons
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
