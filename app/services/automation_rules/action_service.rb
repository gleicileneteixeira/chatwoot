class AutomationRules::ActionService < ActionService
  def initialize(rule, account, conversation)
    super(conversation)
    @rule = rule
    @account = account
    Current.executed_by = rule
  end

  def perform
    @rule.actions.each do |action|
      @conversation.reload
      action = action.with_indifferent_access
      begin
        # Re-check the model allowlist at execution time: never dispatch an
        # arbitrary method name stored in the actions payload.
        next unless @rule.actions_attributes.include?(action[:action_name].to_s)

        send(action[:action_name], action[:action_params])
      rescue StandardError => e
        ChatwootExceptionTracker.new(e, account: @account).capture_exception
      end
    end
  ensure
    Current.reset
  end

  private

  def send_attachment(blob_ids)
    return if conversation_a_tweet?

    return unless @rule.files.attached?

    blobs = ActiveStorage::Blob.where(id: blob_ids)

    return if blobs.blank?

    params = { content: nil, private: false, attachments: blobs }
    Messages::MessageBuilder.new(nil, @conversation, params).perform
  end

  def send_webhook_event(webhook_url)
    payload = @conversation.webhook_data.merge(event: "automation_event.#{@rule.event_name}")
    WebhookJob.perform_later(webhook_url[0], payload)
  end

  def send_message(message)
    return if conversation_a_tweet?

    params = { content: message[0], private: false, content_attributes: { automation_rule_id: @rule.id } }
    Messages::MessageBuilder.new(nil, @conversation, params).perform
  end

  def add_private_note(message)
    return if conversation_a_tweet?

    params = { content: message[0], private: true, content_attributes: { automation_rule_id: @rule.id } }
    Messages::MessageBuilder.new(nil, @conversation.reload, params).perform
  end

  # --- Automação robusta (136): ações de kanban na regra nativa ---
  def current_deal
    @conversation.deals.open.order(:updated_at).last ||
      @conversation.contact&.deals&.open&.order(:updated_at)&.last
  end

  def move_deal_to_stage(params)
    stage = @account.stages.find_by(id: Array(params).first)
    deal = current_deal
    return if stage.blank? || deal.blank?

    deal.update!(stage_id: stage.id, pipeline_id: stage.pipeline_id)
  end

  def create_deal(params)
    pipeline = @account.pipelines.find_by(id: Array(params).first) || @account.pipelines.ordered.first
    return if pipeline.blank? || @conversation.contact.blank?
    return if @conversation.contact.deals.open.where(pipeline: pipeline).exists?

    @account.deals.create!(
      pipeline: pipeline, stage: pipeline.stages.ordered.first,
      contact: @conversation.contact, conversation: @conversation,
      name: @conversation.contact.name, assignee_id: @conversation.assignee_id
    )
  end

  def start_flow(params)
    flow = @account.conversation_flows.active.find_by(id: Array(params).first)
    return if flow.blank?

    ConversationFlows::ExecutorService.new(flow, @conversation, deal: current_deal).start
  end

  def add_contact_label(labels)
    @conversation.contact&.add_labels(Array(labels).flatten)
  end

  def notify_agent(params)
    user = @account.users.find_by(id: Array(params).first) || @conversation.assignee
    return if user.blank?

    NotificationBuilder.new(
      notification_type: 'conversation_mention', user: user,
      account: @account, primary_actor: @conversation
    ).perform
  end

  def send_email_to_team(params)
    teams = Team.where(id: params[0][:team_ids])

    teams.each do |team|
      break unless @account.within_email_rate_limit?

      TeamNotifications::AutomationNotificationMailer.conversation_creation(@conversation, team, params[0][:message])&.deliver_now
      @account.increment_email_sent_count
    end
  end
end
