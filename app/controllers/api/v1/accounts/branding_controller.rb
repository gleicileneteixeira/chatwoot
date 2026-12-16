# Installation branding (logo, favicon, default color) editable from the
# theme dialog. The buyer owns their installation, so account
# administrators (and Super Admins) may change it; everyone else is
# rejected here on the server, not just hidden in the UI.
class Api::V1::Accounts::BrandingController < Api::V1::Accounts::BaseController
  CONFIG_KEYS = %w[LOGO LOGO_DARK LOGO_THUMBNAIL FAVICON BRAND_COLOR INSTALLATION_NAME].freeze
  UPLOAD_KEYS = %w[LOGO LOGO_DARK FAVICON].freeze
  ALLOWED_CONTENT_TYPES = %w[image/jpeg image/png image/gif image/webp].freeze
  MAX_UPLOAD_SIZE = 2.megabytes
  HEX_COLOR = /\A#[0-9a-f]{6}\z/i

  before_action :check_branding_authorization

  def show
    render json: branding_payload
  end

  def update
    values = {}
    UPLOAD_KEYS.each do |key|
      file = params["#{key.downcase}_file"]
      values[key] = upload_url(file) if file.present?
    end
    CONFIG_KEYS.each do |key|
      param = key.downcase
      values[key] = params[param].to_s.strip if params.key?(param) && !values.key?(key)
    end
    # The thumbnail doubles as the small logo/favicon fallback.
    values['LOGO_THUMBNAIL'] ||= values['FAVICON'].presence || values['LOGO'].presence

    error = validation_error(values)
    return render json: { error: error }, status: :unprocessable_entity if error

    values.each do |key, value|
      config = InstallationConfig.find_or_initialize_by(name: key)
      config.value = value.presence
      config.save!
    end
    # Saving here is the buyer taking over the brand: from now on the
    # saved name/logo/color win over the embedded ATTO defaults.
    customized = InstallationConfig.find_or_initialize_by(name: 'BRAND_WHITE_LABEL_CUSTOMIZED')
    customized.value = 'true'
    customized.save!
    # GlobalConfig caches for a day; without clearing, the old brand
    # keeps being served after saving.
    GlobalConfig.clear_cache
    render json: branding_payload
  end

  private

  def check_branding_authorization
    return if current_user.is_a?(SuperAdmin)
    return if Current.account_user&.administrator?

    raise Pundit::NotAuthorizedError
  end

  def branding_payload
    {
      installation_name: InstallationBranding.installation_name,
      logo: InstallationBranding.logo,
      logo_dark: InstallationBranding.logo_dark,
      logo_thumbnail: InstallationBranding.logo_thumbnail,
      favicon: InstallationBranding.favicon,
      brand_color: InstallationBranding.color
    }
  end

  def upload_url(file)
    unless ALLOWED_CONTENT_TYPES.include?(file.content_type)
      raise ActionController::BadRequest, 'unsupported image type'
    end
    raise ActionController::BadRequest, 'image too large' if file.size > MAX_UPLOAD_SIZE

    blob = ActiveStorage::Blob.create_and_upload!(
      io: file.tempfile, filename: file.original_filename, content_type: file.content_type
    )
    url_for(blob)
  end

  def validation_error(values)
    name = values['INSTALLATION_NAME']
    return 'invalid installation name' if name.present? && (name.length > 60 || name.match?(/[<>"]/))

    color = values['BRAND_COLOR']
    return 'invalid brand color' if color.present? && !HEX_COLOR.match?(color)

    %w[LOGO LOGO_DARK LOGO_THUMBNAIL FAVICON].each do |key|
      url = values[key]
      next if url.blank?
      return "invalid #{key.downcase} url" unless url.start_with?('/', 'http://', 'https://')
    end
    nil
  end
end
