-- 292_lembrete_de_indicacao.sql — O lembrete do programa de indicação da RXSync, na resposta da clínica ao check-in do 30º dia
-- (DEC-543, que constrói o que a DEC-397 e a DEC-503 decidiram; trava 168; seção 3.14 de docs/fluxo/negocios.md).
-- Quem usa: o 21, ao ler o contexto da resposta (a ml.pode_lembrar_da_indicacao).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: só o rxsync.indicacao, que passa a construído e continua desligado.
-- O que é: nada sai por iniciativa dela aqui. O check-in do 30º dia é o de sempre e nunca fala de indicação; quando a clínica
--   responde, o servidor diz se a Maria pode lembrar do programa, e a IA só lembra se a resposta for boa.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

UPDATE ml.touch_points SET construido = true, o_que = 'lembrar do programa de indicação quando a clínica responde bem ao check-in do 30º dia, uma vez só (DEC-503, DEC-543)'
WHERE nome = 'rxsync.indicacao' AND NOT construido;

CREATE TABLE IF NOT EXISTS ml.lembretes_de_indicacao (
  id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contato_id  bigint      NOT NULL REFERENCES ml.contatos (id) ON DELETE CASCADE,
  mensagem_id bigint      REFERENCES ml.mensagens (id) ON DELETE SET NULL,
  dito_em     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (contato_id)
);
COMMENT ON TABLE  ml.lembretes_de_indicacao IS 'A quem ela já falou do programa de indicação da RXSync (DEC-543, trava 168): uma linha por contato, para o lembrete ser um só. Nunca o texto.';
COMMENT ON COLUMN ml.lembretes_de_indicacao.contato_id IS 'De quem é; o apagado leva a linha junto.';
COMMENT ON COLUMN ml.lembretes_de_indicacao.mensagem_id IS 'A primeira mensagem dela que falou do programa.';
COMMENT ON COLUMN ml.lembretes_de_indicacao.dito_em IS 'Quando saiu.';

CREATE OR REPLACE FUNCTION ml.fala_da_indicacao(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(ml.texto_plano(p_texto) ~ '\m(link|programa|codigo) de indicac|\mindicar (uma|outra|mais uma) clinica|\mclinica (que voce )?(indicada|indicar|indicou)\M|\mindic\w+.{0,80}\mmes(es)? gratis|\mmes(es)? gratis.{0,80}\mindic', false);
$fn$;
COMMENT ON FUNCTION ml.fala_da_indicacao(text) IS 'Se o texto fala do programa de indicação da RXSync (DEC-543).';
REVOKE ALL ON FUNCTION ml.fala_da_indicacao(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.anotar_lembrete_de_indicacao()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF ml.contato_da_rxsync(NEW.contato_id) AND ml.fala_da_indicacao(NEW.texto) THEN
    INSERT INTO ml.lembretes_de_indicacao (contato_id, mensagem_id) VALUES (NEW.contato_id, NEW.id) ON CONFLICT DO NOTHING;
  END IF;
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  -- A anotação nunca impede a mensagem de ficar marcada como enviada (senão ela sairia de novo). Só o tipo do erro.
  RAISE WARNING 'ml.anotar_lembrete_de_indicacao: %', SQLSTATE;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_lembrete_de_indicacao() IS 'Gatilho da ml.mensagens (DEC-543, trava 168): a mensagem que saiu falando do programa de indicação conta como o lembrete, venha de onde vier.';
REVOKE ALL ON FUNCTION ml.anotar_lembrete_de_indicacao() FROM PUBLIC;
DROP TRIGGER IF EXISTS lembrete_de_indicacao ON ml.mensagens;
CREATE TRIGGER lembrete_de_indicacao AFTER INSERT OR UPDATE OF estado ON ml.mensagens FOR EACH ROW
  WHEN (NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND NEW.contato_id IS NOT NULL AND NEW.texto IS NOT NULL)
  EXECUTE FUNCTION ml.anotar_lembrete_de_indicacao();

-- A palavra que não combina com um lembrete, mesmo que a IA leia a resposta como boa. A negação sai antes ("sem problema nenhum").
CREATE OR REPLACE FUNCTION ml.sinal_de_problema(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(regexp_replace(regexp_replace(ml.texto_plano(p_texto),
      '\m(sem|nenhum|nenhuma|zero|nada de|(nao|nunca) (me |nos )?(tive|tivemos|teve|tem|tenho|temos|deu|da|houve|ha|apareceu|aparece|vi|vimos|achei|encontrei|notei|percebi)) ((mais|um|uma|o|a|nem|nenhum|nenhuma|qualquer|so) )*(problemas?|erros?|reclamac\w*)\M', ' ', 'g'),
      '\mnao (tenho|temos|ha|tem) (nada )?(do |de |o |a )?(que )?reclamar\M|\mnao (e|esta|ta|achei|acho|ficou|foi) (nada |muito |tao )?car[oa]\M', ' ', 'g')
    ~ '\m(cancel\w*|car[oi]s?|carissim[oa]s?|problem\w*|reclam\w*|erros?|errad[oa]s?|errou|errando|erram?|mais ou menos)\M|\m(e|esta|ta|ficou|muito|bem|meio|achei|acho|mensalidade|assinatura) cara\M', false);
$fn$;
COMMENT ON FUNCTION ml.sinal_de_problema(text) IS 'Se a resposta fala em cancelar, caro, problema, reclamação, erro ou "mais ou menos", sem ser para negar: aí o programa de indicação não é lembrado (DEC-543, trava 168). Na dúvida, sim.';
REVOKE ALL ON FUNCTION ml.sinal_de_problema(text) FROM PUBLIC;

-- Na dúvida, não: tudo o que falta ou não se sabe fecha a porta.
CREATE OR REPLACE FUNCTION ml.pode_lembrar_da_indicacao(p_contato bigint, p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; m ml.mensagens; e ml.mensagens; v_ids bigint[];
BEGIN
  IF p_contato IS NULL OR p_mensagem IS NULL OR NOT ml.touch_point_ligado('rxsync.indicacao') OR NOT ml.touch_point_ligado('rxsync.conhecimento')
     OR ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN RETURN false; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.marca IS DISTINCT FROM 'rxsync' OR NOT k.ativo OR k.segurada_em IS NOT NULL OR k.pausado_em IS NOT NULL OR k.so_responder
     OR k.numero_da_assistente_em IS NOT NULL OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
     OR k.estado IN ('saiu', 'sem_interesse', 'nao_atende', 'agora_nao', 'precisa_do_jean', 'quer_fechar') THEN RETURN false; END IF;
  SELECT * INTO e FROM ml.mensagens WHERE id = p_mensagem AND contato_id = k.id AND direcao = 'entrada' AND automatica IS NULL;
  IF NOT FOUND THEN RETURN false; END IF;
  -- O check-in do 30º dia que saiu há até 3 dias, e a pessoa respondeu depois dele.
  SELECT x.* INTO m FROM ml.retomadas r JOIN ml.mensagens x ON x.contato_id = r.contato_id
  WHERE r.contato_id = k.id AND r.marca = 'rxsync' AND r.gatilho = 'cliente.golive' AND r.passo = 2
    AND x.direcao = 'saida' AND x.iniciativa = 'retomada' AND x.estado = 'enviada' AND x.parte_de IS NULL AND x.criada_em >= r.ultima_vez_em
    AND x.enviada_em > now() - interval '3 days'
  ORDER BY x.id LIMIT 1;
  IF NOT FOUND OR e.criada_em < m.enviada_em THEN RETURN false; END IF;
  -- Todos os contatos da pessoa na marca, por qualquer número ou pela mesma conta.
  v_ids := ARRAY(SELECT x.id FROM ml.contatos x WHERE x.marca = k.marca AND (x.numero_hmac = k.numero_hmac OR x.pessoa_id = k.pessoa_id OR x.ref_clinica = k.ref_clinica));
  -- Uma vez só por cliente: já dito, ou a caminho.
  IF EXISTS (SELECT 1 FROM ml.lembretes_de_indicacao l WHERE l.contato_id = ANY (v_ids))
     OR EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = ANY (v_ids) AND x.direcao = 'saida' AND x.estado = 'na_fila' AND ml.fala_da_indicacao(x.texto)) THEN RETURN false; END IF;
  -- Nenhuma conversa aberta quando o check-in saiu (24 horas de silêncio), e a de agora ainda é a resposta a ele.
  IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = ANY (v_ids) AND x.id <> m.id AND x.parte_de IS DISTINCT FROM m.id AND x.criada_em < m.criada_em
               AND (x.direcao = 'entrada' OR x.estado = 'enviada') AND GREATEST(x.criada_em, x.enviada_em) > m.criada_em - interval '24 hours')
     OR (SELECT count(*) FROM ml.mensagens x WHERE x.contato_id = ANY (v_ids) AND x.id > m.id AND x.direcao = 'saida' AND x.estado = 'enviada' AND x.parte_de IS NULL) > 1 THEN RETURN false; END IF;
  -- Nenhum problema aberto: o que espera o Jean, a ajuda da semana, a queda, a cobrança, o cancelamento e o que a resposta diz.
  IF ml.pendente_com_a_pessoa(k.id)
     OR EXISTS (SELECT 1 FROM ml.escaladas s WHERE s.contato_id = ANY (v_ids) AND s.estado = 'esperando')
     OR EXISTS (SELECT 1 FROM ml.ajudas_avisadas a WHERE a.contato_id = ANY (v_ids) AND a.avisada_em > now() - interval '7 days')
     OR EXISTS (SELECT 1 FROM ml.retomadas q WHERE q.contato_id = ANY (v_ids) AND (
          (q.gatilho IN ('whatsapp.caiu', 'cobranca.atrasada') AND q.estado IN ('esperando', 'ativa')) OR (q.gatilho IN ('cliente.cancelamento', 'cliente.parou') AND q.criada_em > now() - interval '30 days')))
     OR EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo WHERE r.pessoa_id = k.pessoa_id AND t.negocio = 'rxsync' AND r.parados_pelo_nao_em IS NOT NULL)
     OR EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = ANY (v_ids) AND x.direcao = 'entrada' AND x.id > m.id AND (ml.sinal_de_ajuda(x.texto) <> '' OR ml.disse_sem_interesse(x.texto) OR ml.sinal_de_problema(x.texto))) THEN RETURN false; END IF;
  -- No ar, com a mensalidade paga em dia e o WhatsApp conectado, dito pela RXSync (o link só aparece a quem já pagou, R-045).
  RETURN EXISTS (SELECT 1 FROM ml.situacoes_rxsync s WHERE s.contato_id = k.id AND s.consultada_em > now() - interval '3 days'
                   AND s.situacao = 'no_ar' AND s.em_dia IS TRUE AND s.whatsapp IS TRUE);
END
$fn$;
COMMENT ON FUNCTION ml.pode_lembrar_da_indicacao(bigint, bigint) IS 'Workflow 21 (DEC-543, trava 168): se a resposta a esta mensagem pode lembrar do programa de indicação: a clínica no ar e paga respondeu ao check-in do 30º dia, sem outra conversa nem problema aberto, e ela nunca falou disso. Se a resposta é boa, quem lê é a IA.';
REVOKE ALL ON FUNCTION ml.pode_lembrar_da_indicacao(bigint, bigint) FROM PUBLIC;
