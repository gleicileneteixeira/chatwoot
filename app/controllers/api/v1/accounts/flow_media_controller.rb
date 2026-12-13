class Api::V1::Accounts::FlowMediaController < Api::V1::Accounts::BaseController
  before_action :current_account
  before_action :fetch_media, only: [:destroy]
  before_action :check_authorization

  def index
    @media = Current.account.flow_media.ordered.with_attached_file
  end

  # Sobe uma vez para a biblioteca: recebe o arquivo já enviado pelo
  # navegador (direct upload) e guarda com nome para reutilizar.
  def create
    blob = ActiveStorage::Blob.find_signed(params[:blob_signed_id].to_s)
    @media_item = Current.account.flow_media.new(
      name: params[:name].presence || blob.filename.to_s,
      kind: FlowMedia.kind_for(blob.content_type)
    )
    @media_item.file.attach(blob)
    @media_item.save!
    render :show, status: :created
  end

  def destroy
    @media_item.destroy!
    head :ok
  end

  private

  def fetch_media
    @media_item = Current.account.flow_media.find(params[:id])
  end
end
