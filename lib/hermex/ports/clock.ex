defmodule Hermex.Ports.Clock do
  @moduledoc """
  Efeito de "que horas são". Existe para que o core receba tempo como
  argumento em vez de chamar `DateTime.utc_now/0`, e para que os testes
  sejam determinísticos.

  O timestamp é autodeclarado: nada aqui prova que a hora é verdadeira.
  Tempo confiável é responsabilidade do log de transparência da Fase 2 —
  o relatório de verificação tem que deixar isso explícito.
  """

  @doc "Unix epoch em microssegundos."
  @callback now_us() :: non_neg_integer()
end
