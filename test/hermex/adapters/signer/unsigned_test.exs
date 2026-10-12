defmodule Hermex.Adapters.Signer.UnsignedTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hermex.Adapters.Signer.Unsigned

  test "alg_id" do
    assert Unsigned.alg_id() == "unsigned"
  end

  test "public_key é vazia" do
    assert Unsigned.public_key(Unsigned.new()) == <<>>
  end

  test "sign devolve assinatura vazia" do
    assert Unsigned.sign(Unsigned.new(), "qualquer coisa") == <<>>
  end

  property "verify sempre aceita, para qualquer chave/mensagem/assinatura" do
    check all(
            public_key <- StreamData.binary(),
            message <- StreamData.binary(),
            signature <- StreamData.binary()
          ) do
      assert Unsigned.verify(public_key, message, signature)
    end
  end
end
