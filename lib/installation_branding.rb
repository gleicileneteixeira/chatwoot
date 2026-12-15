# Installation-wide branding (color, favicon, palette) resolved from
# InstallationConfig, with safe fallbacks so existing installations keep
# their current look when the new configs are still blank.
class InstallationBranding
  VIPER_COLOR = '#6F3935'.freeze
  CHATWOOT_COLOR = '#1F6FEB'.freeze
  HEX_COLOR = /\A#[0-9a-f]{6}\z/i

  class << self
    def installation_name
      GlobalConfig.get_value('INSTALLATION_NAME').presence || 'Chatwoot'
    end

    def viper?
      installation_name == 'ViperChat'
    end

    # BRAND_COLOR wins when set; otherwise Viper installations stay brown
    # and every other installation (including brand-new Chatwoot ones)
    # gets the original Chatwoot blue.
    def color
      configured = GlobalConfig.get_value('BRAND_COLOR').to_s.strip
      return configured.upcase if HEX_COLOR.match?(configured)

      viper? ? VIPER_COLOR : CHATWOOT_COLOR
    end

    # "R G B" triplet for CSS variables that take raw channels
    # (e.g. --brand-color), so the first paint before the JS bundle
    # already uses the configured color instead of the stock blue.
    def color_rgb
      color.delete('#').scan(/../).map { |pair| pair.to_i(16) }.join(' ')
    end

    # Sender fallback when MAILER_SENDER_EMAIL is unset. A Viper
    # installation keeps the exact historical sender; a new Chatwoot
    # installation does not ship Viper branding in outgoing mail.
    def mailer_sender
      ENV.fetch('MAILER_SENDER_EMAIL') do
        viper? ? 'ViperChat <accounts@viperchat.com>' : "#{installation_name} <accounts@chatwoot.com>"
      end
    rescue StandardError
      ENV.fetch('MAILER_SENDER_EMAIL', 'Chatwoot <accounts@chatwoot.com>')
    end

    def custom_favicon?
      GlobalConfig.get_value('FAVICON').present?
    end

    # FAVICON wins; otherwise the logo thumbnail doubles as favicon,
    # which is what existing installations already point at.
    def favicon
      GlobalConfig.get_value('FAVICON').presence ||
        GlobalConfig.get_value('LOGO_THUMBNAIL').presence ||
        '/brand-assets/logo_thumbnail_chatwoot.svg'
    end

    # The brown SCSS palette is only forced when the effective color is
    # the Viper brown. BRAND_PALETTE=default still disables it entirely.
    def palette_class
      return nil if ENV['BRAND_PALETTE'] == 'default'

      color == VIPER_COLOR ? 'brand-viper' : nil
    end

    # True while the installation still uses the stock Viper icon set in
    # public/ (no custom favicon on a Viper-named installation).
    def stock_viper_icons?
      viper? && !custom_favicon?
    end
  end
end
