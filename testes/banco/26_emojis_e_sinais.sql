-- Teste: os emojis que passavam (⌚ ⏰ ™ © ‼) e os sinais que passavam (― ‒ ： ‹ ›), da revisão da Fase 2 (DEC-119).
-- Dados inventados.
BEGIN;
DO $t$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['Te vejo às 9h ⌚', 'Ok ⏰', 'Marca™', 'Direitos ©', 'Atenção‼', 'Registrado ®', 'Perfeito 😊', 'Certo ✅', 'Ok 👍🏽'] LOOP
    ASSERT (ml.conferir_saida(f, NULL, '{}')->'motivos') ? 'emoji', 'o emoji passou: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Bom dia, tudo bem?', 'O prazo é de 10-15 dias, às 08:00.', 'Ótimo, R$ 25,00 a unidade.', 'Combinado!',
    'Furo de ⌀ 10mm', '● Item um', '■ Item dois', 'Temperatura de 30°, ½ metro', 'Vai de A → B'] LOOP
    ASSERT NOT ((ml.conferir_saida(f, NULL, '{}')->'motivos') ? 'emoji'), 'um texto comum virou emoji: ' || f;
  END LOOP;
  ASSERT ml.limpar_sinais('Oi ― tudo bem') = 'Oi, tudo bem', 'a barra horizontal: ' || ml.limpar_sinais('Oi ― tudo bem');
  ASSERT ml.limpar_sinais('de 10‒15 dias') = 'de 10-15 dias', 'o traço de número: ' || ml.limpar_sinais('de 10‒15 dias');
  ASSERT ml.limpar_sinais('Assunto： orçamento') = 'Assunto, orçamento', 'o dois-pontos de largura cheia: ' || ml.limpar_sinais('Assunto： orçamento');
  ASSERT ml.limpar_sinais('o ‹modelo› novo') = 'o "modelo" novo', 'as aspas angulares simples: ' || ml.limpar_sinais('o ‹modelo› novo');
  ASSERT ml.limpar_sinais('às 08：00') = 'às 08:00', 'a hora com o dois-pontos de largura cheia: ' || ml.limpar_sinais('às 08：00');
  ASSERT ml.limpar_sinais('Oi — tudo bem… «certo»') = 'Oi, tudo bem. "certo"', 'os sinais de antes';
  ASSERT ml.limpar_sinais('Ok , certo .') = 'Ok, certo.', 'o espaço antes da pontuação';
  ASSERT (ml.conferir_saida('É do TOADA', NULL, '{}')->'motivos') ? 'nome_fora_do_em_nome_de', 'o TOADA passou';
  ASSERT EXISTS (SELECT 1 FROM ml.nomes_fechados WHERE nome = 'Toada'), 'o Toada fora da lista fechada';
  ASSERT (ml.conferir_saida('É do Toada', NULL, '{}')->'motivos') ? 'nome_fora_do_em_nome_de', 'o Toada passou';
  ASSERT NOT ((ml.conferir_saida('Seguimos nessa toada então', NULL, '{}')->'motivos') ? 'nome_fora_do_em_nome_de'), 'a palavra toada virou o Toada';
END
$t$;
ROLLBACK;
