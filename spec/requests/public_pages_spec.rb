require 'rails_helper'

RSpec.describe 'Public pages (ATTO landing)', type: :request do
  it 'serves the public landing at root without login' do
    get '/'
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Atenda, organize e venda em um só lugar')
    expect(response.body).to include('Área de membros')
    expect(response.body).to include('/privacidade')
    expect(response.body).to include('/termos')
    expect(response.body).to include('Big Créditos')
    expect(response.body).to include('Gleicilene Dias Teixeira')
    expect(response.body).to include('gleicileneteixeira.gd@gmail.com')
    expect(response.body).to include('(31) 99177-7947')
  end

  it 'redirects a logged-in user from root straight to the app' do
    cookies[:cw_d_session_info] = 'session'
    get '/'
    expect(response).to redirect_to('/app')
  end

  it 'serves privacy and terms publicly' do
    get '/privacidade'
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Política de Privacidade')
    expect(response.body).to include('Big Créditos')
    expect(response.body).to include('Gleicilene Dias Teixeira')
    expect(response.body).to include('31/12/2026')
    expect(response.body).not_to include('a confirmar')
    expect(response.body).not_to include('Minuta')

    get '/termos'
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Termos de Uso')
    expect(response.body).to include('Big Créditos')
    expect(response.body).to include('Gleicilene Dias Teixeira')
    expect(response.body).to include('31/12/2026')
    expect(response.body).not_to include('a confirmar')
    expect(response.body).not_to include('Minuta')
  end
end
