-- 150_juntar_fichas_do_crm.sql — Quando a mesma pessoa troca de número e já existe uma ficha do CRM com o número novo, as
-- duas fichas se juntam: a antiga não é mais apagada com as relações, a linha do tempo e as notas (DEC-363; o caso raro
-- que o revisor do #203 deixou nas Pendências).
-- O que é:
-- - ml.juntar_pessoas_crm(de, para) (nova): passa à ficha "para" as relações (a do mesmo tipo fica a mais recente, e
--   a linha do tempo e as perguntas da outra vão para ela), a linha do tempo, as notas e os contatos da ficha "de", junta
--   as datas e a empresa, e só então apaga a "de";
-- - o gatilho crm_juntar_fichas na ml.contatos: o contato que passa da ficha antiga para a ficha do próprio número novo
--   (a ml.api_evento_da_pessoa do sql/146 e a importação do sql/124), com a ficha antiga sem nenhum outro contato, junta
--   as duas. O contato que passa a ter ficha pela primeira vez, ou cuja ficha antiga segue com outro contato, não muda.
-- Quem usa: o 93 (pela ml.api_evento_da_pessoa) e o 90 (pela ml.api_importar_contato).
-- Apaga dado: não (a ficha antiga só sai depois de tudo passar para a nova).
-- Pode rodar de novo: sim (CREATE OR REPLACE, DROP TRIGGER IF EXISTS).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.juntar_pessoas_crm(p_de bigint, p_para bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; q ml.relacoes; d ml.pessoas;
BEGIN
  IF p_de IS NULL OR p_para IS NULL OR p_de = p_para THEN RETURN; END IF;
  SELECT * INTO d FROM ml.pessoas WHERE id = p_de FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE id = p_para) THEN RETURN; END IF;
  -- As relações: uma por tipo (UNIQUE). No mesmo tipo, fica a que mudou por último, e a outra entrega a ela a linha do
  -- tempo e as perguntas ao Jean antes de sair.
  FOR r IN SELECT * FROM ml.relacoes WHERE pessoa_id = p_de ORDER BY id LOOP
    SELECT * INTO q FROM ml.relacoes WHERE pessoa_id = p_para AND tipo = r.tipo FOR UPDATE;
    IF NOT FOUND THEN
      UPDATE ml.relacoes SET pessoa_id = p_para WHERE id = r.id;
    ELSIF r.atualizada_em > q.atualizada_em THEN
      UPDATE ml.atividades SET relacao_id = r.id WHERE relacao_id = q.id;
      UPDATE ml.perguntas_crm g SET relacao_id = r.id WHERE g.relacao_id = q.id
        AND NOT EXISTS (SELECT 1 FROM ml.perguntas_crm o WHERE o.relacao_id = r.id AND o.tipo = g.tipo AND o.referencia = g.referencia);
      DELETE FROM ml.relacoes WHERE id = q.id;
      UPDATE ml.relacoes SET pessoa_id = p_para WHERE id = r.id;
    ELSE
      UPDATE ml.atividades SET relacao_id = q.id WHERE relacao_id = r.id;
      UPDATE ml.perguntas_crm g SET relacao_id = q.id WHERE g.relacao_id = r.id
        AND NOT EXISTS (SELECT 1 FROM ml.perguntas_crm o WHERE o.relacao_id = q.id AND o.tipo = g.tipo AND o.referencia = g.referencia);
      DELETE FROM ml.relacoes WHERE id = r.id;
    END IF;
  END LOOP;
  UPDATE ml.atividades SET pessoa_id = p_para WHERE pessoa_id = p_de;
  UPDATE ml.notas_pessoa SET pessoa_id = p_para WHERE pessoa_id = p_de;
  UPDATE ml.contatos SET pessoa_id = p_para WHERE pessoa_id = p_de;
  UPDATE ml.pessoas SET primeira_conversa_em = LEAST(primeira_conversa_em, d.primeira_conversa_em),
    ultima_conversa_em = GREATEST(ultima_conversa_em, d.ultima_conversa_em),
    empresa_id = COALESCE(empresa_id, d.empresa_id)
  WHERE id = p_para;
  DELETE FROM ml.pessoas WHERE id = p_de;
END
$fn$;
COMMENT ON FUNCTION ml.juntar_pessoas_crm(bigint, bigint) IS 'Junta duas fichas do CRM da mesma pessoa: as relações (no mesmo tipo, a mais recente, com a linha do tempo e as perguntas da outra), a linha do tempo, as notas e os contatos passam à ficha "para", e só então a "de" sai (DEC-363).';
REVOKE ALL ON FUNCTION ml.juntar_pessoas_crm(bigint, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_juntar_fichas()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- Só a troca de ficha pela ficha do próprio número novo, com a antiga sem nenhum outro contato.
  IF EXISTS (SELECT 1 FROM ml.pessoas p WHERE p.id = NEW.pessoa_id AND p.numero_hmac = NEW.numero_hmac)
     AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.pessoa_id = OLD.pessoa_id) THEN
    PERFORM ml.juntar_pessoas_crm(OLD.pessoa_id, NEW.pessoa_id);
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_juntar_fichas() IS 'Gatilho da ml.contatos: o contato que passa da ficha antiga para a ficha do próprio número novo, com a antiga sem outro contato, junta as duas fichas (DEC-363).';
REVOKE ALL ON FUNCTION ml.crm_juntar_fichas() FROM PUBLIC;
DROP TRIGGER IF EXISTS crm_juntar_fichas ON ml.contatos;
CREATE TRIGGER crm_juntar_fichas AFTER UPDATE OF pessoa_id ON ml.contatos FOR EACH ROW
  WHEN (OLD.pessoa_id IS NOT NULL AND NEW.pessoa_id IS NOT NULL AND OLD.pessoa_id <> NEW.pessoa_id)
  EXECUTE FUNCTION ml.crm_juntar_fichas();
