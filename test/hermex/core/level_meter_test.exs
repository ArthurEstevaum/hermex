defmodule Hermex.Core.LevelMeterTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hermex.Core.LevelMeter

  test "bloco vazio é 0.0" do
    for bits <- [8, 16, 24, 32] do
      assert LevelMeter.rms(<<>>, bits) == 0.0
    end
  end

  test "silêncio é 0.0" do
    assert LevelMeter.rms(:binary.copy(<<0, 0>>, 100), 16) == 0.0
    # 8 bits sem sinal: silêncio é 128, não 0
    assert LevelMeter.rms(:binary.copy(<<128>>, 100), 8) == 0.0
  end

  test "onda quadrada em escala cheia é ~1.0" do
    full_scale = :binary.copy(<<0x00, 0x80>>, 100)
    assert_in_delta LevelMeter.rms(full_scale, 16), 1.0, 0.001
  end

  test "metade da escala é ~0.5" do
    half = :binary.copy(<<0x00, 0x40>>, 100)
    assert_in_delta LevelMeter.rms(half, 16), 0.5, 0.001
  end

  test "bytes incompletos para uma amostra são ignorados" do
    assert LevelMeter.rms(<<1>>, 16) == 0.0
  end

  property "o resultado está sempre em 0.0..1.0" do
    check all(
            bits <- StreamData.member_of([8, 16, 24, 32]),
            audio <- StreamData.binary(max_length: 64)
          ) do
      level = LevelMeter.rms(audio, bits)

      assert level >= 0.0
      assert level <= 1.0
    end
  end
end
