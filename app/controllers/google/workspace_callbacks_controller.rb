# Volta do login do Google para Agenda + Contatos.
# Troca o código por tokens (senha nunca passa por aqui) e volta
# para a tela da integração já sincronizando.
class Google::WorkspaceCallbacksController < ApplicationController
  def show
    account_sgid, user_sgid = params[:state].to_s.split('.', 2)
    account = GlobalID::Locator.locate_signed(account_sgid, for: 'google_workspace')
    user = GlobalID::Locator.locate_signed(user_sgid, for: 'google_workspace')
    return redirect_to '/' if account.blank? || user.blank? || params[:code].blank?

    tokens = exchange_code(params[:code])
    email = fetch_email(tokens['access_token'])
    connection = GoogleConnection.find_or_initialize_by(account: account, user: user)
    connection.assign_attributes(
      google_email: email,
      access_token: tokens['access_token'],
      expires_at: Time.current + tokens['expires_in'].to_i.seconds,
      last_error: nil
    )
    connection.refresh_token = tokens['refresh_token'] if tokens['refresh_token'].present?
    connection.save!
    Google::SyncJob.perform_later(connection.id)
    redirect_to "#{base_url}/app/accounts/#{account.id}/settings/integrations/google_workspace?connected=1"
  rescue StandardError => e
    Rails.logger.error("[GoogleWorkspace] callback #{e.class}: #{e.message}")
    redirect_to "#{base_url}/app/accounts/#{account&.id}/settings/integrations/google_workspace?error=1"
  end

  private

  def exchange_code(code)
    response = Faraday.post('https://oauth2.googleapis.com/token') do |req|
      req.headers['Content-Type'] = 'application/x-www-form-urlencoded'
      req.body = URI.encode_www_form(
        client_id: GlobalConfigService.load('GOOGLE_OAUTH_CLIENT_ID', nil),
        client_secret: GlobalConfigService.load('GOOGLE_OAUTH_CLIENT_SECRET', nil),
        code: code,
        grant_type: 'authorization_code',
        redirect_uri: "#{base_url}/google/workspace/callback"
      )
    end
    raise "Troca de código Google #{response.status}" unless response.success?

    JSON.parse(response.body)
  end

  def fetch_email(access_token)
    response = Faraday.get('https://openidconnect.googleapis.com/v1/userinfo') do |req|
      req.headers['Authorization'] = "Bearer #{access_token}"
    end
    raise "Userinfo Google #{response.status}" unless response.success?

    JSON.parse(response.body)['email']
  end

  def base_url
    ENV.fetch('FRONTEND_URL', 'http://localhost:3000')
  end
end
