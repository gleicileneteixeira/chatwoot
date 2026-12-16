# Installation-wide branding (color, favicon, palette) resolved from
# InstallationConfig, with safe fallbacks so existing installations keep
# their current look when the new configs are still blank.
#
# The installation formerly branded ViperChat is now ATTO CRM, with the
# ATTO logo/favicon embedded in the image so nothing depends on a manual
# upload. An installation already set up (accounts exist) is the ATTO
# installation even when an old name/logo/color is still saved in the
# database: saved legacy values never win over the embedded brand. A
# buyer only takes over the brand by saving in the white-label fields
# (Nome do sistema/logo/cor), which sets BRAND_WHITE_LABEL_CUSTOMIZED;
# from then on their saved name/logo/color win. Every installation is
# born ATTO CRM, including a brand-new one before onboarding (owner
# decision 2026-12-16); white label is how a buyer makes it theirs.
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
      return ATTO_NAME if atto?
      return raw_installation_name if white_label_customized? && raw_installation_name.present?

      raw_installation_name || ATTO_NAME
    end

    # True only after a buyer saves name/logo/color in the white-label
    # fields (BrandingController sets it). Values saved before that --
    # including an uploaded legacy ViperChat logo -- do not count.
    def white_label_customized?
      GlobalConfig.get_value('BRAND_WHITE_LABEL_CUSTOMIZED').to_s == 'true'
    end

    # ATTO is the product identity from birth: fresh installs, legacy
    # names and stock Chatwoot names all read ATTO CRM. The only way
    # out is a buyer saving their own name in the white-label fields.
    def atto?
      return false if white_label_customized? && raw_installation_name.present? &&
                      ![LEGACY_NAME, 'Chatwoot', ATTO_NAME].include?(raw_installation_name)

      true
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
      return installation_name unless white_label_customized?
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
      if HEX_COLOR.match?(configured) && white_label_customized?
        return ATTO_COLOR if atto? && [VIPER_COLOR, CHATWOOT_COLOR].include?(configured.upcase)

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

    # Embedded ATTO assets/color are the product default from birth,
    # and stay as fallback even after the buyer renames the system
    # until they save their own logo/color in the white-label fields.
    def atto_defaults?
      true
    end

    # Saved logo/favicon only wins after the buyer saves it through
    # the white-label fields; a legacy upload from before the rename
    # must not resurrect the old brand over the embedded ATTO assets.
    def custom_value(key)
      return nil unless white_label_customized?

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
