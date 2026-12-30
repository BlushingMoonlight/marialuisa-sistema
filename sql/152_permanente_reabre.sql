-- 152_permanente_reabre.sql — A missão permanente nunca deixa um lead do site sem resposta (DEC-365).
-- O que é: a ml.missao_permanente (sobre a do sql/080) reabre a permanente da marca que estiver encerrada, antes de o
-- lead novo do site entrar nela. A permanente fechava quando ficava sem ninguém, pelo "esquecer" (o workflow 54 e o
-- pessoa.esquecer dos negócios, sql/124 e sql/095), e o lead que chegava depois entrava inativo numa missão
-- encerrada: o 93 abria a vez e avisava o Jean, mas o 61 não escrevia, e nada saía. A pausada pelo Jean continua
-- pausada (é escolha dele, e o lead espera a retomada da missão). Na reabertura, a vez que ainda estava aberta para
-- quem já estava na permanente encerrada acaba (parada, "desligada"): essa pessoa não recebe nada atrasado sem o Jean
-- decidir; só o lead que chega agora é atendido.
-- Quem usa: o 93 (a ml.api_evento_da_pessoa) e o 95 (a ficha do site da AVX), que pegam a permanente por esta função,
-- e a importação dos contatos antigos da AVX (a ml.api_importar_contato, sql/124), que também reabre.
-- Apaga dado: não. Muda dado: sim, no Merge a permanente encerrada já reabre (pedido do Jean, 10/12, 23h42: tudo ligado),
--   e a vez de quem já estava nela acaba, sem mensagem atrasada; depois, reabre também quando chega um lead.
-- Pode rodar de novo: sim (CREATE OR REPLACE).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.missao_permanente(p_marca text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_id bigint; v_nome text;
BEGIN
  IF p_marca NOT IN ('rxsync', 'avx') THEN RETURN NULL; END IF;
  SELECT id INTO v_id FROM ml.missoes WHERE marca = p_marca AND permanente;
  IF v_id IS NOT NULL THEN
    -- Ela é permanente: a encerrada (pelo "esquecer" do último contato, ou à mão) reabre para o lead que chega (DEC-365).
    UPDATE ml.missoes SET estado = 'em_andamento', encerrada_em = NULL WHERE id = v_id AND estado = 'encerrada';
    IF FOUND THEN
      -- Quem já estava nela, com a missão parada, não recebe a vez atrasada: ela acaba aqui (o Jean decide o resto).
      UPDATE ml.retomadas r SET estado = 'parada', motivo = 'desligada', acabou_em = now()
      FROM ml.contatos k WHERE k.id = r.contato_id AND k.missao_id = v_id AND r.estado IN ('esperando', 'ativa');
    END IF;
    RETURN v_id;
  END IF;
  v_nome := (SELECT m.nome FROM ml.marcas m WHERE m.marca = p_marca);
  INSERT INTO ml.missoes (papel, negocio, marca, papel_negocio, permanente, estado, objetivo, publico, em_nome_de, aprovar_antes,
                          apelido, janela, ritmo_prospeccao)
  VALUES ('prospeccao', p_marca, p_marca, CASE p_marca WHEN 'rxsync' THEN 2 ELSE 3 END, true, 'em_andamento',
          'Atender quem deixou o telefone no site da ' || v_nome, 'Quem preencheu a ficha, o formulário ou o mini teste no site da ' || v_nome,
          v_nome, false, 'o atendimento da ' || v_nome, ml.janela_padrao(),
          '{"intervalo_min": 3, "por_dia": 40}'::jsonb)
  ON CONFLICT (marca) WHERE permanente DO NOTHING
  RETURNING id INTO v_id;
  RETURN COALESCE(v_id, (SELECT id FROM ml.missoes WHERE marca = p_marca AND permanente));
END
$fn$;
COMMENT ON FUNCTION ml.missao_permanente(text) IS 'A missão permanente de atendimento da marca ("o atendimento da RXSync"), criada no primeiro evento com o <marca>.retomada ligado, com a janela padrão (DEC-260, DEC-263); a encerrada reabre quando o lead chega, para nunca deixar um lead do site sem resposta, e a vez aberta de quem já estava nela acaba (DEC-365).';
REVOKE ALL ON FUNCTION ml.missao_permanente(text) FROM PUBLIC;

-- Pedido do Jean (10/12, 23h42): a permanente fica ligada já, sem esperar o próximo lead; quem já estava nela (todos
-- atendidos por outras missões) não recebe nada atrasado.
SELECT ml.missao_permanente(m.marca) FROM ml.missoes m WHERE m.permanente AND m.estado = 'encerrada';
