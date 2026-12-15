# Busca sem depender de acento, sem exigir a extensão unaccent no
# Postgres: o termo digitado é normalizado em Ruby (José -> Jose) e a
# coluna é normalizada no SQL com translate() para as letras latinas
# acentuadas mais comuns. A condição original continua junto (OR),
# então nada que já era achado deixa de ser achado; maiúscula e
# minúscula já eram ignoradas pelo ILIKE.
module Search::AccentInsensitive
  ACCENT_GROUPS = {
    'a' => 'áàâãäåāăąǎȁȃạảấầẩẫậắằẳẵặ',
    'c' => 'çćĉċč',
    'd' => 'ďđð',
    'e' => 'éèêëēĕėęěȅȇẹẻẽếềểễệ',
    'g' => 'ĝğġģ',
    'h' => 'ĥħ',
    'i' => 'íìîïĩīĭįıǐȉȋịỉ',
    'j' => 'ĵ',
    'k' => 'ķ',
    'l' => 'ĺļľŀł',
    'n' => 'ñńņňŋ',
    'o' => 'óòôõöøōŏőơǒǿȍȏọỏốồổỗộớờởỡợ',
    'r' => 'ŕŗřȑȓ',
    's' => 'śŝşšș',
    't' => 'ţťŧț',
    'u' => 'úùûüũūŭůűųǔȕȗụủứừửữự',
    'y' => 'ýÿŷ',
    'z' => 'źżž'
  }.freeze

  ACCENTED_CHARACTERS = (ACCENT_GROUPS.values.join + ACCENT_GROUPS.values.join.upcase).freeze
  BASE_CHARACTERS = ACCENT_GROUPS.map { |base, characters| base * characters.length }.join.then do |base_characters|
    (base_characters + base_characters.upcase).freeze
  end

  private

  # Coluna é sempre um nome interno fixo do código (nunca entrada do
  # usuário); os valores vão por bind (:search e :search_normalized).
  def accent_insensitive_condition(column)
    normalized_column = "regexp_replace(translate(COALESCE(#{column}, ''), " \
                        "'#{ACCENTED_CHARACTERS}', '#{BASE_CHARACTERS}'), " \
                        "'[' || chr(768) || '-' || chr(879) || ']', '', 'g')"
    "(#{column} ILIKE :search OR #{normalized_column} ILIKE :search_normalized)"
  end

  def normalized_search_pattern(term)
    normalized = term.to_s.unicode_normalize(:nfkd).gsub(/\p{Mn}/, '')
    "%#{ActiveRecord::Base.sanitize_sql_like(normalized)}%"
  end
end
