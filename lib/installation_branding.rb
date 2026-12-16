# Installation-wide branding (color, favicon, palette) resolved from
# InstallationConfig, with safe fallbacks so existing installations keep
# their current look when the new configs are still blank.
#
# The installation formerly branded ViperChat is now ATTO CRM, with the
# ATTO logo/favicon embedded in the image so nothing depends on a manual
# upload. An installation already set up (accounts exist) whose name is
# still Chatwoot/ViperChat/blank is the ATTO installation; a brand-new
# installation before onboarding still reads Chatwoot, and any buyer
# white label with its own name/logo keeps it (uploads always win).
# Legacy identity, kept commented for future reference (owner request
# 2026-12-16: do not delete, do not restore without her say-so):
#   ViperChat — name 'ViperChat', brown #6F3935 (dark #5B2F2B),
#     stock logos /brand-assets/logo.svg, logo_dark.svg,
#     logo_thumbnail.svg.
#   Chatwoot — name 'Chatwoot', light blue #1F6FEB (dark #2F6FCE),
#     stock logos /brand-assets/logo_chatwoot.svg,
#     logo_dark_chatwoot.svg, logo_thumbnail_chatwoot.svg.
# Current identity: ATTO CRM — navy #0B1220, blue #3B82F6, purple
# #8B5CF6; text on navy uses #E2E8F0 (15.2:1) and dark text on the
# light background (17.5:1), so the dark blue never fights the
# writing in either theme. #3B82F6 itself is an accent (5.1:1 on
# navy); small text on white uses the darker palette steps.
class InstallationBranding
  ATTO_NAME = 'ATTO CRM'.freeze
  LEGACY_NAME = 'ViperChat'.freeze
  ATTO_COLOR = '#3B82F6'.freeze
  ATTO_DARK_COLOR = '#0B1220'.freeze
  # Retired Viper brown, kept only to recognize and replace it.
  VIPER_COLOR = '#6F3935'.freeze
  CHATWOOT_COLOR = '#1F6FEB'.freeze
  HEX_COLOR = /\A#[0-9a-f]{6}\z/i
  ATTO_LOGO = '/brand-assets/logo_atto.svg'.freeze
  ATTO_LOGO_DARK = '/brand-assets/logo_dark_atto.svg'.freeze
  ATTO_LOGO_THUMBNAIL = '/brand-assets/logo_thumbnail_atto.svg'.freeze
  ATTO_FAVICON = '/brand-assets/favicon_atto.svg'.freeze
  # Stock paths shipped in the image (current and retired). A configured
  # value outside this set was uploaded/linked by the owner and wins.
  STOCK_LOGOS = [
    ATTO_LOGO, ATTO_LOGO_DARK, ATTO_LOGO_THUMBNAIL, ATTO_FAVICON,
    '/brand-assets/logo_chatwoot.svg', '/brand-assets/logo_dark_chatwoot.svg',
    '/brand-assets/logo_thumbnail_chatwoot.svg',
    '/brand-assets/logo.svg', '/brand-assets/logo_dark.svg',
    '/brand-assets/logo_thumbnail.svg'
  ].freeze

  class << self
    def raw_installation_name
      GlobalConfig.get_value('INSTALLATION_NAME').presence
    end

    def installation_name
      atto? ? ATTO_NAME : (raw_installation_name || 'Chatwoot')
    end

    # ATTO when named so, when carrying the legacy name, or when an
    # already-set-up installation still carries the stock Chatwoot name
    # (or none): that is this product, not a fresh Chatwoot install.
    def atto?
      return true if [LEGACY_NAME, ATTO_NAME].include?(raw_installation_name)

      (raw_installation_name.nil? || raw_installation_name == 'Chatwoot') &&
        existing_installation?
    end

    def existing_installation?
      Rails.cache.fetch('installation_branding/existing', expires_in: 1.minute) do
        Account.exists? || SuperAdmin.exists?
      end
    rescue StandardError
      false
    end

    # Effective branding values to merge over raw GlobalConfig wherever
    # a page renders name/logo, so stock values never leak Chatwoot.
    def global_config_overrides
      {
        'INSTALLATION_NAME' => installation_name,
        'BRAND_NAME' => brand_name,
        'LOGO' => logo,
        'LOGO_DARK' => logo_dark,
        'LOGO_THUMBNAIL' => logo_thumbnail,
        'FAVICON' => favicon
      }
    end

    # "Powered by" brand: stock Chatwoot/ViperChat values follow the
    # installation name; a buyer's own brand name is kept.
    def brand_name
      configured = GlobalConfig.get_value('BRAND_NAME').presence
      return installation_name if configured.nil? || %w[Chatwoot ViperChat].include?(configured)

      configured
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

      atto_defaults? ? ATTO_COLOR : CHATWOOT_COLOR
    end

    # Splash/background color for the installed shortcut: ATTO navy.
    def background_color
      atto_defaults? ? ATTO_DARK_COLOR : color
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
      custom_value('FAVICON').present?
    end

    # Owner upload/link wins; otherwise the embedded ATTO assets on the
    # ATTO installation and the stock Chatwoot assets anywhere else.
    def logo
      custom_value('LOGO') || (atto_defaults? ? ATTO_LOGO : '/brand-assets/logo_chatwoot.svg')
    end

    def logo_dark
      custom_value('LOGO_DARK') || (atto_defaults? ? ATTO_LOGO_DARK : '/brand-assets/logo_dark_chatwoot.svg')
    end

    def logo_thumbnail
      custom_value('LOGO_THUMBNAIL') || custom_value('FAVICON') ||
        (atto_defaults? ? ATTO_LOGO_THUMBNAIL : '/brand-assets/logo_thumbnail_chatwoot.svg')
    end

    def favicon
      custom_value('FAVICON') || custom_value('LOGO_THUMBNAIL') ||
        (atto_defaults? ? ATTO_FAVICON : '/brand-assets/logo_thumbnail_chatwoot.svg')
    end

    # Embedded ATTO assets/color are the product default on any set-up
    # installation, even after the buyer renames the system; only a
    # brand-new installation before onboarding keeps Chatwoot stock.
    def atto_defaults?
      atto? || existing_installation?
    end

    def custom_value(key)
      value = GlobalConfig.get_value(key).presence
      value unless value.nil? || STOCK_LOGOS.include?(value)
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
