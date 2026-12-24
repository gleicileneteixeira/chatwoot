require 'rails_helper'

describe Kanban::TaskReminderJob do
  let(:account) { create(:account) }
  let(:assignee) { create(:user, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:pipeline) { Pipeline.create!(account: account, name: 'Sales') }
  let(:stage) { Stage.create!(account: account, pipeline: pipeline, name: 'New Lead') }
  let(:deal) do
    Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: contact,
                 name: 'Negócio', assignee: assignee)
  end

  def create_reminder(scheduled_at:, done_at: nil)
    Event.create!(account: account, deal: deal, contact: contact, kind: 'activity',
                  schedule_type: 'reminder', title: 'Ligar para o cliente',
                  scheduled_at: scheduled_at, done_at: done_at)
  end

  before do
    allow(WebPush).to receive(:payload_send).and_return(true)
    allow(VapidService).to receive(:public_key).and_return('test-public')
    allow(VapidService).to receive(:private_key).and_return('test-private')
    allow(GlobalConfigService).to receive(:load).with('LOGO_THUMBNAIL', nil).and_return(nil)
    create(:notification_subscription, user: assignee)
  end

  it 'pushes the deal assignee when a reminder comes due and marks it notified' do
    event = create_reminder(scheduled_at: 5.minutes.ago)

    described_class.perform_now

    expect(WebPush).to have_received(:payload_send) do |payload|
      message = JSON.parse(payload[:message])
      expect(message['tag']).to eq("task_reminder_#{event.id}")
      expect(message['body']).to include('Ligar para o cliente')
    end
    expect(event.reload.reminded_at).to be_present
  end

  it 'does not notify twice' do
    create_reminder(scheduled_at: 5.minutes.ago)

    described_class.perform_now
    described_class.perform_now

    expect(WebPush).to have_received(:payload_send).once
  end

  it 'silently marks reminders older than 24h instead of flooding (anti-despejo)' do
    event = create_reminder(scheduled_at: 3.days.ago)

    described_class.perform_now

    expect(WebPush).not_to have_received(:payload_send)
    expect(event.reload.reminded_at).to be_present
  end

  it 'ignores future and completed reminders' do
    future = create_reminder(scheduled_at: 1.hour.from_now)
    done = create_reminder(scheduled_at: 5.minutes.ago, done_at: Time.current)

    described_class.perform_now

    expect(WebPush).not_to have_received(:payload_send)
    expect(future.reload.reminded_at).to be_nil
    expect(done.reload.reminded_at).to be_nil
  end
  it 'a constante do job carrega pelo namespace Kanban (autoload)' do
    expect(Kanban::TaskReminderJob).to eq described_class
    expect(Kanban::DealTaskMessageJob).to be < ApplicationJob
  end
end
