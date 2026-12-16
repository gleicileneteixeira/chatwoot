# Installation-wide branding (color, favicon, palette) resolved from
# InstallationConfig, with safe fallbacks so existing installations keep
# their current look when the new configs are still blank.
#
# The installation formerly branded ViperChat is now ATTO CRM. The old
# name/color may still sit in InstallationConfig, so they are mapped
# here instead of requiring a database change; a fresh installation
# (Chatwoot) and any buyer white label keep their own name and color.
class InstallationBranding
  ATTO_NAME = 'ATTO CRM'.freeze
  LEGACY_NAME = 'ViperChat'.freeze
  ATTO_COLOR = '#3B82F6'.freeze
  ATTO_DARK_COLOR = '#0B1220'.freeze
  # Retired Viper brown, kept only to recognize and replace it.
  VIPER_COLOR = '#6F3935'.freeze
  CHATWOOT_COLOR = '#1F6FEB'.freeze
  HEX_COLOR = /\A#[0-9a-f]{6}\z/i

  class << self
    def raw_installation_name
      GlobalConfig.get_value('INSTALLATION_NAME').presence || 'Chatwoot'
    end

    def installation_name
      raw_installation_name == LEGACY_NAME ? ATTO_NAME : raw_installation_name
    end

    def atto?
      [LEGACY_NAME, ATTO_NAME].include?(raw_installation_name)
    end

    # Legacy predicate kept for existing internal callers; it now means
    # "this is the ATTO CRM installation".
    def viper?
      atto?
    end

    # BRAND_COLOR wins when set, except the retired Viper brown on the
    # ATTO installation. Without a configured color, ATTO installations
    # get the ATTO blue and every other installation (including
    # brand-new Chatwoot ones) gets the original Chatwoot blue.
    def color
      configured = GlobalConfig.get_value('BRAND_COLOR').to_s.strip
      if HEX_COLOR.match?(configured)
        return ATTO_COLOR if atto? && configured.upcase == VIPER_COLOR

        return configured.upcase
      end

      atto? ? ATTO_COLOR : CHATWOOT_COLOR
    end

    # Splash/background color for the installed shortcut: ATTO navy.
    def background_color
      atto? ? ATTO_DARK_COLOR : color
    end

    # "R G B" triplet for CSS variables that take raw channels
    # (e.g. --brand-color), so the first paint before the JS bundle
    # already uses the configured color instead of the stock blue.
    def color_rgb
      color.delete('#').scan(/../).map { |pair| pair.to_i(16) }.join(' ')
    end

    # Sender fallback when MAILER_SENDER_EMAIL is unset, named after the
    # installation so outgoing mail carries the current brand.
    def mailer_sender
      ENV.fetch('MAILER_SENDER_EMAIL') do
        "#{installation_name} <accounts@chatwoot.com>"
      end
    rescue StandardError
      ENV.fetch('MAILER_SENDER_EMAIL', 'Chatwoot <accounts@chatwoot.com>')
    end

    def custom_favicon?
      GlobalConfig.get_value('FAVICON').present?
    end

    # FAVICON wins; otherwise the logo thumbnail doubles as favicon,
    # which is what existing installations already point at. The retired
    # Viper stock thumbnail is never served again.
    def favicon
      configured = GlobalConfig.get_value('FAVICON').presence ||
                   GlobalConfig.get_value('LOGO_THUMBNAIL').presence
      return configured if configured && configured != '/brand-assets/logo_thumbnail.svg'

      '/brand-assets/logo_thumbnail_chatwoot.svg'
    end

    # The brown palette class is retired with the Viper brand; the ATTO
    # colors are painted from the configured color instead.
    def palette_class
      nil
    end

    # The stock Viper icon set in public/ is retired: icons always come
    # from the uploaded favicon/logo (or the Chatwoot fallback), never
    # from the old Viper PNGs. Method kept for existing callers.
    def stock_viper_icons?
      false
    end
  end
end
