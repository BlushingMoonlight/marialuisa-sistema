-- Teste: saúde e vida pessoal fora da ficha de passagem e do recado (DEC-270, L-013, trava 90, sql/084). A dor e as
-- objeções com uma palavra da lista da trava 53 não são gravadas nem vão no aviso; a de negócio, sim; o assunto do
-- recado com uma delas vira "um assunto pessoal". Dados inventados.
BEGIN;
DO $t$
DECLARE rx bigint; sec bigint; k bigint; q bigint; r jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, papel, negocio)
  VALUES ('em_andamento', 'Prospecção de clínicas', 'clínicas', 'a RXSync', false, 'prospeccao', 'rxsync') RETURNING id INTO rx;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (rx, 'empresa', 'Clínica de teste', '55119876' || '58801', encode(sha256('ficha88a'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', 'lead')
  RETURNING id INTO k;

  -- A dor com saúde da pessoa e a objeção com a família não entram; o orçamento e o próximo passo, sim.
  r := ml.gravar_ficha(k, 'lead', 'a doutora está em tratamento de câncer e quer ajuda na agenda', 'até 400 por mês', NULL,
                       'o marido acha caro', 'terça às 10h, por vídeo');
  ASSERT r->>'aviso' = 'ficha_de_passagem', 'a ficha não avisou: ' || COALESCE(r::text, 'nulo');
  ASSERT r->>'detalhe' NOT ILIKE '%câncer%' AND r->>'detalhe' NOT ILIKE '%marido%', 'o dado sensível foi no aviso: ' || (r->>'detalhe');
  ASSERT r->>'detalhe' LIKE 'a dor, fica só na conversa.%' AND r->>'detalhe' LIKE '%As objeções, ficam só na conversa.%',
    'o aviso não diz que ficou na conversa: ' || (r->>'detalhe');
  ASSERT (SELECT dor IS NULL AND objecoes IS NULL AND orcamento = 'até 400 por mês' FROM ml.fichas_passagem WHERE contato_id = k),
         'a ficha gravou o dado sensível ou perdeu o resto';
  -- Atualizar a mesma ficha com outra dor sensível não a grava; a dor de negócio, sim.
  PERFORM ml.gravar_ficha(k, 'lead', 'ela está com depressão', NULL, NULL, NULL, 'terça às 10h, por vídeo');
  ASSERT (SELECT dor IS NULL FROM ml.fichas_passagem WHERE contato_id = k), 'a atualização gravou a dor sensível';
  PERFORM ml.gravar_ficha(k, 'lead', 'perdem as mensagens da noite, umas 30 por semana', NULL, NULL, 'o preço', 'terça às 10h, por vídeo');
  ASSERT (SELECT dor = 'perdem as mensagens da noite, umas 30 por semana' AND objecoes = 'o preço' FROM ml.fichas_passagem WHERE contato_id = k),
         'a dor de negócio não entrou';

  -- O recado: o assunto pessoal vira "um assunto pessoal"; o de negócio fica como veio.
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, papel)
  VALUES ('em_andamento', 'Secretária', 'quem escreve', 'o Jean', false, 'secretaria') RETURNING id INTO sec;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (sec, 'pessoa', 'Fulano Exemplo', '55119876' || '58802', encode(sha256('ficha88b'::bytea), 'hex'), 'indicacao_jean', 'teste', 'teste', 'respondeu')
  RETURNING id INTO q;
  r := ml.gravar_recado(q, 'Fulano Exemplo', 'O pai dele faleceu e quer remarcar a visita', 'false');
  ASSERT r->>'aviso' = 'recado' AND r->>'detalhe' NOT ILIKE '%faleceu%', 'o recado levou o dado sensível: ' || COALESCE(r::text, 'nulo');
  ASSERT (SELECT assunto FROM ml.recados WHERE contato_id = q) = 'um assunto pessoal, que fica só na conversa', 'o recado gravou o dado sensível';
  -- Outro recado pessoal no mesmo dia, depois dos 30 minutos: também avisa, mesmo com o mesmo texto gravado.
  UPDATE ml.recados SET criado_em = now() - interval '40 minutes' WHERE contato_id = q;
  ASSERT ml.gravar_recado(q, NULL, 'A esposa dele está internada', 'false')->>'aviso' = 'recado', 'o segundo recado pessoal sumiu';
  UPDATE ml.recados SET criado_em = now() - interval '2 days' WHERE contato_id = q;
  r := ml.gravar_recado(q, NULL, 'Quer um orçamento de automação para a sala', 'false');
  ASSERT r->>'detalhe' LIKE '%Quer um orçamento de automação para a sala', 'o recado de negócio mudou: ' || COALESCE(r::text, 'nulo');
END
$t$;
ROLLBACK;
