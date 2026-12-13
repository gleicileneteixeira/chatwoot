# Tela Configurações → Integrações → Google Agenda e Contatos.
class Api::V1::Accounts::GoogleWorkspaceController < Api::V1::Accounts::BaseController
  before_action :check_admin

  SCOPES = [
    'email', 'profile',
    'https://www.googleapis.com/auth/calendar.events',
    'https://www.googleapis.com/auth/contacts'
  ].join(' ').freeze

  def show
    render json: payload
  end

  # Devolve a URL de login do Google; a tela redireciona a pessoa para lá.
  def authorize
    return render json: { error: 'not_configured' }, status: :unprocessable_entity unless GoogleConnection.configured?
    return render json: { error: 'encryption_required' }, status: :unprocessable_entity unless Chatwoot.encryption_configured?

    state = [Current.account.to_sgid(expires_in: 15.minutes, for: 'google_workspace').to_s,
             Current.user.to_sgid(expires_in: 15.minutes, for: 'google_workspace').to_s].join('.')
    url = 'https://accounts.google.com/o/oauth2/v2/auth?' + URI.encode_www_form(
      client_id: GlobalConfigService.load('GOOGLE_OAUTH_CLIENT_ID', nil),
      redirect_uri: "#{base_url}/google/workspace/callback",
      response_type: 'code',
      scope: SCOPES,
      access_type: 'offline',
      prompt: 'consent',
      state: state
    )
    render json: { url: url }
  end

  def update
    connection.update!(params.permit(:sync_calendar, :sync_contacts, :calendar_id))
    render json: payload
  end

  def sync_now
    Google::SyncJob.perform_later(connection.id)
    render json: payload
  end

  def destroy
    connection.destroy!
    render json: payload
  end

  private

  def connection
    @connection ||= GoogleConnection.find_by!(account: Current.account, user: Current.user)
  end

  def payload
    conn = GoogleConnection.find_by(account: Current.account, user: Current.user)
    {
      configured: GoogleConnection.configured?,
      encryption_configured: Chatwoot.encryption_configured?,
      connection: conn && {
        google_email: conn.google_email,
        calendar_id: conn.calendar_id,
        sync_calendar: conn.sync_calendar,
        sync_contacts: conn.sync_contacts,
        last_synced_at: conn.last_synced_at,
        last_error: conn.last_error
      },
      upcoming_events: conn ? conn.google_calendar_events.upcoming.limit(50).map { |event|
        { id: event.id, title: event.title, starts_at: event.starts_at,
          ends_at: event.ends_at, all_day: event.all_day, html_link: event.html_link }
      } : []
    }
  end

  def base_url
    ENV.fetch('FRONTEND_URL', 'http://localhost:3000')
  end

  def check_admin
    raise Pundit::NotAuthorizedError unless Current.account_user.administrator?
  end
end
