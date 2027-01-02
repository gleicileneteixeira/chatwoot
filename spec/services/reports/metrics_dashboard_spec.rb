require 'rails_helper'

# Pacote 46: métricas quebrava com 500 PG::GroupingError porque o
# default_scope de Message (order created_at) entrava no GROUP BY
# por caixa. A contagem de recebidas precisa tirar a ordenação.
RSpec.describe Reports::MetricsDashboard do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  before do
    create(:message, account: account, inbox: inbox, conversation: conversation,
                     message_type: :incoming, private: false)
    create(:message, account: account, inbox: inbox, conversation: conversation,
                     message_type: :incoming, private: false)
    create(:message, account: account, inbox: inbox, conversation: conversation,
                     message_type: :outgoing, private: false)
  end

  it 'counts incoming messages by inbox without grouping error' do
    result = described_class.new(
      account: account, since: 1.day.ago, until_time: Time.current
    ).perform

    expect(result[:messages_received][:total]).to eq(2)
    expect(result[:messages_received][:by_channel].first[:inbox_id]).to eq(inbox.id)
    expect(result[:messages_received][:by_channel].first[:count]).to eq(2)
  end
end
