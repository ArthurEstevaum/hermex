defmodule Hermex.Support.Generators do
  @moduledoc """
  Geradores StreamData compartilhados pelos testes de propriedade do core.
  """

  use ExUnitProperties

  alias Hermex.Core.{ChunkRecord, SessionHeader}

  def bytes(n), do: StreamData.binary(length: n)

  def session_id, do: bytes(16)
  def hash, do: bytes(32)

  def session_header do
    gen all(
          session_id <- session_id(),
          alg_id <- StreamData.member_of(["ed25519", "unsigned"]),
          public_key <- StreamData.one_of([bytes(32), bytes(0)]),
          sample_rate <- StreamData.integer(1..192_000),
          channels <- StreamData.integer(1..8),
          bits_per_sample <- StreamData.member_of([8, 16, 24, 32]),
          samples_per_chunk <- StreamData.integer(1..100_000),
          started_at_us <- StreamData.integer(0..18_446_744_073_709_551_615)
        ) do
      %SessionHeader{
        session_id: session_id,
        alg_id: alg_id,
        public_key: public_key,
        sample_rate: sample_rate,
        channels: channels,
        bits_per_sample: bits_per_sample,
        samples_per_chunk: samples_per_chunk,
        started_at_us: started_at_us
      }
    end
  end

  def chunk_record do
    gen all(
          session_id <- session_id(),
          index <- StreamData.integer(0..18_446_744_073_709_551_615),
          captured_at_us <- StreamData.integer(0..18_446_744_073_709_551_615),
          audio_hash <- hash(),
          prev_hash <- hash()
        ) do
      %ChunkRecord{
        session_id: session_id,
        index: index,
        captured_at_us: captured_at_us,
        audio_hash: audio_hash,
        prev_hash: prev_hash
      }
    end
  end
end
