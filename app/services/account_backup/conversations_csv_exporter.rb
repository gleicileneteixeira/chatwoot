require 'csv'

module AccountBackup
  # Planilha de conversas com filtros de período, caixa, atendente e status.
  # Mesmo formato dos negócios: separador `;` e BOM UTF-8 para o Excel em
  # pt-BR abrir direto. Roda em job, sem travar a tela.
  class ConversationsCsvExporter
    STATUS_LABELS = { 'open' => 'Aberta', 'resolved' => 'Resolvida', 'pending' => 'Pendente', 'snoozed' => 'Adiada' }.freeze
    HEADERS = ['Contato', 'Telefone', 'E-mail', 'Caixa', 'Atendente', 'Status',
               'Criada em', 'Primeira resposta', 'Última atividade', 'Última mensagem'].freeze

    def initialize(account, filters = {})
      @account = account
      @filters = filters.with_indifferent_access
    end

    def generate
      csv = CSV.generate(col_sep: ';', write_headers: true, headers: HEADERS) do |out|
        scope.in_batches(of: 500) do |batch|
          conversations = batch.includes(:contact, :inbox, :assignee).to_a
          previews = last_message_previews(conversations.map(&:id))
          conversations.each { |conversation| out << row_for(conversation, previews[conversation.id]) }
        end
      end
      csv.prepend("\uFEFF")
    end

    private

    def scope
      conversations = @account.conversations.order(:created_at)
      conversations = conversations.where(created_at: @filters[:since]..) if @filters[:since].present?
      conversations = conversations.where(created_at: ..@filters[:until]) if @filters[:until].present?
      conversations = conversations.where(inbox_id: @filters[:inbox_id]) if @filters[:inbox_id].present?
      conversations = conversations.where(assignee_id: @filters[:assignee_id]) if @filters[:assignee_id].present?
      if @filters[:status].present? && Conversation.statuses.key?(@filters[:status].to_s)
        conversations = conversations.where(status: @filters[:status])
      end
      conversations
    end

    def last_message_previews(conversation_ids)
      return {} if conversation_ids.empty?

      Message.where(conversation_id: conversation_ids)
             .where.not(content: [nil, ''])
             .order(:conversation_id, created_at: :desc, id: :desc)
             .select('DISTINCT ON (conversation_id) conversation_id, content')
             .to_h { |message| [message.conversation_id, message.content] }
    end

    def row_for(conversation, preview)
      [
        conversation.contact&.name,
        conversation.contact&.phone_number,
        conversation.contact&.email,
        conversation.inbox&.name,
        conversation.assignee&.name,
        STATUS_LABELS[conversation.status] || conversation.status,
        format_time(conversation.created_at),
        format_time(conversation.first_reply_created_at),
        format_time(conversation.last_activity_at),
        preview.to_s.gsub(/\s+/, ' ').strip.truncate(200)
      ]
    end

    def format_time(time)
      time&.in_time_zone(@account.reporting_timezone.presence || Time.zone)&.strftime('%d/%m/%Y %H:%M')
    end
  end
end
