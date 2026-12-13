# frozen_string_literal: true

require 'zlib'
require 'csv'

module AiHub
  # Lê a base de conhecimento sem gem nova: PDF com texto (fluxos
  # FlateDecode), Word .docx e Excel .xlsx (zip de XML lido com Zlib),
  # CSV/TXT e planilha do Sheets publicada (exportação CSV pública).
  # PDF escaneado (imagem) não tem texto para ler e cai em erro visível.
  class KnowledgeExtractor
    MAX_BYTES = 20.megabytes

    class << self
      def from_upload(attachment)
        blob = attachment.blob
        raise 'Arquivo maior que 20 MB' if blob.byte_size > MAX_BYTES

        data = blob.download
        extract(data, blob.filename.to_s.downcase)
      end

      def from_sheets(url)
        export_url = sheets_export_url(url)
        text = nil
        SafeFetch.fetch(export_url, allowed_content_type_prefixes: ['text/'],
                                    allowed_content_types: ['text/csv', 'application/octet-stream']) do |result|
          text = File.read(result.tempfile.path)
        end
        csv_to_text(text.to_s)
      end

      def sheets_export_url(url)
        id = url.to_s[%r{docs\.google\.com/spreadsheets/d/([\w-]+)}, 1]
        raise 'Link do Sheets inválido: cole o link da planilha publicada/compartilhada' if id.blank?

        gid = url.to_s[/[#&]gid=(\d+)/, 1] || '0'
        "https://docs.google.com/spreadsheets/d/#{id}/export?format=csv&gid=#{gid}"
      end

      def extract(data, filename)
        case File.extname(filename)
        when '.pdf' then pdf_text(data)
        when '.docx' then docx_text(data)
        when '.xlsx' then xlsx_text(data)
        when '.csv' then csv_to_text(data)
        when '.txt', '.md' then data.dup.force_encoding('UTF-8').scrub
        else raise 'Formato não suportado: use PDF, Word (.docx), Excel (.xlsx), CSV ou TXT'
        end
      end

      def csv_to_text(raw)
        rows = CSV.parse(raw.to_s.dup.force_encoding('UTF-8').scrub)
        rows.map { |row| row.compact.join(' | ') }.reject(&:blank?).join("\n")
      rescue CSV::MalformedCSVError
        raw.to_s
      end

      # --- PDF: infla os fluxos e junta as strings dos operadores Tj/TJ ---
      def pdf_text(data)
        parts = []
        data.scan(/stream\r?\n(.*?)endstream/m) do |(stream)|
          inflated = begin
            Zlib::Inflate.inflate(stream)
          rescue Zlib::Error
            stream
          end
          inflated.scan(/\((?:\\.|[^()\\])*\)\s*Tj/) { |m| parts << pdf_unescape(m) }
          inflated.scan(/\[(.*?)\]\s*TJ/m) do |(array)|
            parts << array.scan(/\((?:\\.|[^()\\])*\)/).map { |s| pdf_unescape(s) }.join
          end
        end
        text = parts.join(' ').gsub(/\s+/, ' ').strip
        raise 'PDF sem texto legível (pode ser escaneado/imagem)' if text.blank?

        text
      end

      def pdf_unescape(str)
        inner = str[/\A\((.*)\)/m, 1].to_s
        inner.gsub(/\\([()\\])/, '\1').gsub('\\n', "\n")
             .dup.force_encoding('UTF-8').scrub
      end

      # --- ZIP mínimo (docx/xlsx): entradas stored ou deflate ---
      def zip_entries(data)
        entries = {}
        offset = 0
        while (idx = data.index("PK\x03\x04".b, offset))
          break if idx + 30 > data.bytesize

          _sig, _ver, _flags, method, _time, _date, _crc, comp_size, _raw_size, name_len, extra_len =
            data[idx, 30].unpack('VvvvvvVVVvv')
          name = data[idx + 30, name_len].to_s
          start = idx + 30 + name_len + extra_len
          if comp_size.positive?
            payload = data[start, comp_size]
            entries[name] = if method == 8
                              begin
                                Zlib::Inflate.new(-Zlib::MAX_WBITS).inflate(payload)
                              rescue Zlib::Error
                                nil
                              end
                            else
                              payload
                            end
            offset = start + comp_size
          else
            offset = start
          end
        end
        entries.compact
      end

      def docx_text(data)
        xml = zip_entries(data)['word/document.xml']
        raise 'Word inválido: não achei o texto do documento' if xml.blank?

        xml = xml.dup.force_encoding('UTF-8').scrub
        xml.gsub(%r{</w:p>}, "\n").gsub(/<[^>]+>/, '')
           .gsub('&amp;', '&').gsub('&lt;', '<').gsub('&gt;', '>')
           .lines.map(&:strip).reject(&:blank?).join("\n")
      end

      def xlsx_text(data)
        entries = zip_entries(data)
        shared = []
        if entries['xl/sharedStrings.xml'].present?
          xml = entries['xl/sharedStrings.xml'].dup.force_encoding('UTF-8').scrub
          shared = xml.scan(%r{<si>(.*?)</si>}m).map do |(si)|
            si.scan(%r{<t[^>]*>(.*?)</t>}m).flatten.join
          end
        end
        lines = []
        entries.keys.grep(%r{\Axl/worksheets/sheet\d+\.xml\z}).sort.each do |sheet|
          xml = entries[sheet].dup.force_encoding('UTF-8').scrub
          xml.scan(%r{<row[^>]*>(.*?)</row>}m) do |(row)|
            cells = row.scan(%r{<c[^>]*(?:\st="s")?[^>]*>(?:<v>(.*?)</v>)?}m).flatten
            values = row.scan(%r{<c([^>]*)>(.*?)</c>}m).map do |attrs, inner|
              value = inner[%r{<v>(.*?)</v>}m, 1] || inner.scan(%r{<t[^>]*>(.*?)</t>}m).flatten.join
              attrs.include?('t="s"') && value.present? ? shared[value.to_i] : value
            end
            line = values.compact.map(&:to_s).reject(&:blank?).join(' | ')
            lines << line if line.present?
            _ = cells
          end
        end
        raise 'Excel sem texto legível' if lines.empty?

        lines.join("\n")
      end
    end
  end
end
