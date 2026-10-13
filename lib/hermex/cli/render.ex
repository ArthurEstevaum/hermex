defmodule Hermex.CLI.Render do
  @moduledoc "Apresentação da CLI com Owl. Nada aqui decide nada."

  alias Hermex.Core.Report

  @status_colors %{
    ok: :green,
    bad_signature: :red,
    audio_mismatch: :magenta,
    broken_link: :yellow,
    wrong_session: :cyan,
    out_of_order: :blue
  }

  @status_labels %{
    ok: "íntegro",
    bad_signature: "assinatura inválida",
    audio_mismatch: "áudio não bate com o hash",
    broken_link: "elo da cadeia quebrado",
    wrong_session: "bloco de outra sessão",
    out_of_order: "índice fora de ordem"
  }

  @session_colors %{
    sealed: :green,
    unsealed: :yellow,
    seal_mismatch: :red,
    truncated: :red
  }

  @session_labels %{
    sealed: "selada — a sessão atesta onde terminou",
    unsealed: "sem selo — pode ter sido interrompida; não dá para saber onde terminava",
    seal_mismatch: "selo com assinatura inválida — não dá para confiar nele",
    truncated: "selo válido, mas os blocos presentes não batem com o que ele atesta"
  }

  @spec verify_report(Report.t(), map(), keyword()) :: :ok
  def verify_report(%Report{} = report, session, opts \\ []) do
    header = session.header.payload

    Owl.IO.puts(["\n", Owl.Data.tag("sessão ", :faint), session_id(header.session_id)])
    puts_header_facts(header, report)
    puts_integrity_bar(report.blocks)
    puts_failures(report.blocks)
    puts_session_status(report.session_status)
    puts_extra_audio(Map.get(session, :extra_audio_bytes, 0))
    puts_caveats(header, Keyword.get(opts, :pinned_alg?, false))

    :ok
  end

  @spec clip_report(Report.t(), Range.t()) :: :ok
  def clip_report(%Report{} = report, from..to//_) do
    Owl.IO.puts(["\n", Owl.Data.tag("trecho ", :faint), "blocos #{from}..#{to}"])
    puts_integrity_bar(report.blocks)
    puts_failures(report.blocks)

    Owl.IO.puts([
      "\n",
      Owl.Data.tag(
        "O trecho prova ser uma fatia contígua e inalterada da sessão. O primeiro bloco\n" <>
          "não tem elo verificável: sem o resto da cadeia, nada diz que ele é o bloco #{from}\n" <>
          "e não outro ponto da mesma sessão.",
        :faint
      )
    ])

    :ok
  end

  @spec recording_chunk(non_neg_integer(), float(), float()) :: :ok
  def recording_chunk(index, level, elapsed_seconds) do
    Owl.IO.puts([
      Owl.Data.tag("bloco #{String.pad_leading(to_string(index), 4)} ", :faint),
      Owl.Data.tag("assinado ", :green),
      Owl.Data.tag("#{format_seconds(elapsed_seconds)} ", :faint),
      level_bar(level)
    ])
  end

  @spec attack_results([map()]) :: :ok
  def attack_results(results) do
    Enum.each(results, fn result ->
      Owl.IO.puts([
        "\n",
        Owl.Box.new(
          [
            Owl.Data.tag(result.explanation, :faint),
            "\n\n",
            outcome_line("só-hash  (Unsigned)   ", result.unsigned),
            "\n",
            outcome_line("assinado (Ed25519)    ", result.signed)
          ],
          title: " #{result.name} ",
          padding_x: 1,
          border_style: :solid_rounded,
          border_tag: :faint,
          min_width: 78,
          max_width: 82,
          word_wrap: :normal
        )
      ])
    end)

    Owl.IO.puts([
      "\n",
      Owl.Data.tag(
        "A cadeia de hashes sozinha pega edições desleixadas. Só a assinatura pega um\n" <>
          "atacante que recalcula a cadeia inteira — recalcular hash não exige a chave privada.\n" <>
          "E nenhum dos dois pega truncamento sem selo: é exatamente para isso que o selo existe.",
        :faint
      )
    ])

    :ok
  end

  defp outcome_line(label, :detected),
    do: [label, Owl.Data.tag("detectado", :green)]

  defp outcome_line(label, :undetected),
    do: [label, Owl.Data.tag("passou despercebido", :red)]

  defp puts_header_facts(header, report) do
    Owl.IO.puts([
      "  ",
      header_valid_tag(report.header_valid?),
      Owl.Data.tag(
        "  #{header.sample_rate} Hz · #{header.channels} canal(is) · #{header.bits_per_sample} bits · " <>
          "#{header.samples_per_chunk} amostras/bloco · alg #{header.alg_id}",
        :faint
      )
    ])
  end

  defp header_valid_tag(true), do: Owl.Data.tag("cabeçalho íntegro", :green)
  defp header_valid_tag(false), do: Owl.Data.tag("CABEÇALHO INVÁLIDO", :red)
  defp header_valid_tag(nil), do: Owl.Data.tag("cabeçalho não verificado", :faint)

  defp puts_integrity_bar([]) do
    Owl.IO.puts(["\n  ", Owl.Data.tag("(nenhum bloco)", :faint)])
  end

  defp puts_integrity_bar(blocks) do
    bar = Enum.map(blocks, fn {_index, status} -> Owl.Data.tag("█", color(status)) end)

    Owl.IO.puts(["\n  ", bar, Owl.Data.tag("  #{length(blocks)} blocos", :faint)])
    Owl.IO.puts(["  ", legend(blocks)])
  end

  defp legend(blocks) do
    blocks
    |> Enum.map(fn {_index, status} -> status end)
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.map(fn status ->
      [Owl.Data.tag("█ ", color(status)), Owl.Data.tag("#{label(status)}  ", :faint)]
    end)
  end

  defp puts_failures(blocks) do
    failures = Enum.reject(blocks, fn {_index, status} -> status == :ok end)

    if failures != [] do
      rows =
        Enum.map(failures, fn {index, status} ->
          %{"bloco" => to_string(index), "falha" => label(status)}
        end)

      Owl.IO.puts(["\n", Owl.Table.new(rows, border_style: :solid_rounded)])
    end
  end

  defp puts_session_status(nil), do: :ok

  defp puts_session_status(status) do
    Owl.IO.puts([
      "\n  ",
      Owl.Data.tag(to_string(status), Map.fetch!(@session_colors, status)),
      Owl.Data.tag("  #{Map.fetch!(@session_labels, status)}", :faint)
    ])
  end

  defp puts_extra_audio(0), do: :ok

  defp puts_extra_audio(bytes) do
    Owl.IO.puts([
      "  ",
      Owl.Data.tag("ÁUDIO APENSADO", :red),
      Owl.Data.tag("  #{bytes} bytes no fim de audio.raw que nenhum bloco cobre", :faint)
    ])
  end

  defp puts_caveats(header, pinned_alg?) do
    algorithm_caveat =
      if pinned_alg? do
        "Algoritmo fixado por --alg: um arquivo que declarasse outro seria rejeitado."
      else
        "Algoritmo veio do próprio arquivo (#{header.alg_id}). Use --alg para fixá-lo e " <>
          "impedir downgrade."
      end

    Owl.IO.puts([
      "\n",
      Owl.Data.tag(
        [
          "  chave pública: #{fingerprint(header.public_key)}\n",
          "  Isto só prova que o arquivo é consistente com essa chave — não de quem ela é.\n",
          "  Compare a impressão digital com uma fonte confiável, ou fixe com --pubkey.\n",
          "  O timestamp é autodeclarado: #{format_timestamp(header.started_at_us)}.\n",
          "  Nada aqui prova a hora; tempo confiável é o log de transparência da Fase 2.\n",
          "  #{algorithm_caveat}"
        ],
        :faint
      )
    ])
  end

  defp level_bar(level, width \\ 24) do
    filled = round(level * width)

    [
      Owl.Data.tag(String.duplicate("▇", filled), level_color(level)),
      Owl.Data.tag(String.duplicate("·", width - filled), :faint)
    ]
  end

  defp level_color(level) when level > 0.9, do: :red
  defp level_color(level) when level > 0.6, do: :yellow
  defp level_color(_level), do: :green

  defp color(status), do: Map.fetch!(@status_colors, status)
  defp label(status), do: Map.fetch!(@status_labels, status)

  defp session_id(session_id), do: Base.encode16(session_id, case: :lower)

  defp fingerprint(<<>>), do: "(nenhuma — modo só-hash)"

  defp fingerprint(public_key) do
    :sha256
    |> :crypto.hash(public_key)
    |> Base.encode16(case: :lower)
    |> String.slice(0, 32)
    |> String.replace(~r/(.{4})(?=.)/, "\\1:")
  end

  defp format_seconds(seconds) do
    minutes = trunc(seconds) |> div(60)
    rest = seconds - minutes * 60

    "#{String.pad_leading(to_string(minutes), 2, "0")}:#{:erlang.float_to_binary(rest, decimals: 1)}"
  end

  defp format_timestamp(us) do
    case DateTime.from_unix(us, :microsecond) do
      {:ok, datetime} -> DateTime.to_string(datetime)
      {:error, _reason} -> "#{us} µs (inválido)"
    end
  end
end
