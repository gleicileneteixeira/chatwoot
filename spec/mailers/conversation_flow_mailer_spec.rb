require 'rails_helper'

RSpec.describe ConversationFlowMailer do
  it 'builds a plain text email with an escaped HTML part' do
    mail = nil
    with_modified_env SMTP_ADDRESS: 'smtp.exemplo.com' do
      mail = described_class.flow_email(to: ['equipe@exemplo.com'], subject: 'Lead novo',
                                        body: "Olá,\n<script>alert(1)</script>").message
    end

    expect(mail.to).to eq(['equipe@exemplo.com'])
    expect(mail.subject).to eq('Lead novo')
    expect(mail.text_part.body.decoded).to include('<script>alert(1)</script>')
    expect(mail.html_part.body.decoded).to include('&lt;script&gt;')
    expect(mail.html_part.body.decoded).not_to include('<script>')
  end
end
