# Email genérico do construtor de fluxos (bloco send_email): o
# projeto não tinha um mailer de texto livre, então este é o mínimo
# no padrão dos outros (ApplicationMailer, remetente da instalação
# via InstallationBranding.mailer_sender, guarda de SMTP). O corpo
# é texto puro configurado no bloco: vai como texto e como HTML
# escapado, sem template Liquid para o texto do usuário nunca virar
# código de template.
class ConversationFlowMailer < ApplicationMailer
  def flow_email(to:, subject:, body:)
    return unless smtp_config_set_or_development?

    mail(to: to, subject: subject) do |format|
      format.text { render plain: body }
      format.html { render html: ERB::Util.html_escape(body).gsub("\n", '<br>').html_safe, layout: false }
    end
  end
end
