# ATTO CRM — páginas públicas (landing, Privacidade e Termos).
# Visitante sem login vê a landing na raiz; quem já está logado
# (cookie de sessão do próprio sistema) vai direto para /app.
# Não mexe em login, sessão, PWA, notificações nem canais.
class PublicPagesController < ActionController::Base
  layout 'public_pages'

  def landing
    return redirect_to '/app' if logged_in?

    @page_title = 'ATTO CRM — Atenda, organize e venda em um só lugar'
    @page_description = 'Conversas de WhatsApp e TikTok, kanban de negócios, ' \
                        'automação por etapa e Hub de IA em uma única ferramenta.'
  end

  def privacy
    @page_title = 'Política de Privacidade — ATTO CRM'
    @page_description = 'Como o ATTO CRM trata dados pessoais e conversas.'
  end

  def terms
    @page_title = 'Termos de Uso — ATTO CRM'
    @page_description = 'Condições de uso da plataforma ATTO CRM.'
  end

  private

  # Mesmo cookie que o frontend usa para saber que há sessão
  # (v3/helpers/AuthHelper.js: Cookies.get('cw_d_session_info')).
  def logged_in?
    cookies[:cw_d_session_info].present?
  end
end
