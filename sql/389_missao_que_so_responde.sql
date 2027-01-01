-- 389_missao_que_so_responde.sql — Nas missões que a empresa de agentes abriu, ela só responde, também a quem responde depois (DEC-646; DEC-617, trava 52).
-- Quem usa: o 20 e o 21, quando a pessoa escreve; o 61, que não acha retorno a mandar.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: sim, só marca as missões que a empresa abriu. Nada sai a contato e nada liga.
-- O que é: a DEC-617 diz que, nessas missões, ela só responde se escreverem, sem retorno por iniciativa dela. O sql/354 parou os retornos de quem
--   já estava em conversa em 29/12/2026. Quem ainda não tinha respondido, ou só tinha a resposta de um robô, ficou de fora: se escrevesse depois e
--   parasse, ela mandaria até 3 retornos sozinha. Agora a missão guarda que só responde, e a conversa que abre nela nasce com os retornos parados
--   pelo Jean. O "voltar os retornos" dele continua soltando.
-- Funções recriadas a partir da última versão: desmarcar_so_robo.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.missoes ADD COLUMN IF NOT EXISTS so_responde boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.missoes.so_responde IS 'Ela só responde nesta missão, sem retorno por iniciativa dela (DEC-617, DEC-646): as que o Jean não mandou abrir.';

-- A marca da empresa saiu do banco no sql/354. Ficou o nome que ele mesmo escreveu, no apelido e no objetivo: os dois têm de bater, letra por letra, com
-- o público e o dia em que a missão nasceu, antes de a empresa sair.
UPDATE ml.missoes mi SET so_responde = true
WHERE NOT mi.so_responde AND mi.papel = 'prospeccao' AND NOT mi.permanente AND mi.criada_em < timestamptz '2026-12-30 00:00-03'
  AND mi.apelido = left('a prospecção de ' || replace(mi.publico, '_', ' ') || ', ' || to_char(mi.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM'), 120)
  AND mi.objetivo = left('Prospecção de ' || replace(mi.publico, '_', ' '), 2000);

CREATE OR REPLACE FUNCTION ml.so_responde_na_missao()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- Só quando a conversa abre: a primeira resposta à abertura, ou a volta de quem tinha fechado. Depois disso, quem solta é o Jean, e fica solto.
  IF NEW.etapa IN ('contatado', 'perdido') OR NEW.etapa_por = 'jean' OR NEW.parados_pelo_jean_em IS NOT NULL
     OR (TG_OP = 'UPDATE' AND OLD.etapa NOT IN ('contatado', 'perdido')) THEN
    RETURN NEW;
  END IF;
  IF EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.so_responde
               AND mi.id = COALESCE((SELECT k.missao_id FROM ml.contatos k WHERE k.id = NEW.contato_id), NEW.missao_origem_id)) THEN
    NEW.retornos_parados := true;
    NEW.parados_pelo_jean_em := now();
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.so_responde_na_missao() IS 'A conversa que abre numa missão que só responde nasce com os retornos parados pelo Jean (DEC-617, DEC-646, trava 52).';
DROP TRIGGER IF EXISTS so_responde_na_missao ON ml.relacoes;
CREATE TRIGGER so_responde_na_missao BEFORE INSERT OR UPDATE OF etapa ON ml.relacoes FOR EACH ROW EXECUTE FUNCTION ml.so_responde_na_missao();

CREATE OR REPLACE FUNCTION ml.desmarcar_so_robo(p_contato bigint, p_humano boolean DEFAULT false)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO 'ml', 'pg_catalog', 'pg_temp'
AS $function$
DECLARE k ml.contatos; v_tinha boolean; r record;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  -- A resposta automática (a mensagem de ausência ou de saudação do WhatsApp Business, DEC-424, trava 129) não é uma
  -- pessoa, mesmo que a IA não tenha visto: conta como robô, a resposta dela não sai e a marca fica. Só com o texto
  -- pronto, na hora dele e sem sinal de pessoa da IA (ml.entrada_automatica).
  IF ml.entrada_automatica(k.id, p_humano) IS NOT NULL THEN
    PERFORM ml.marcar_so_robo(k.id, p_humano);
    RETURN false;
  END IF;
  v_tinha := ml.so_robo_na_pessoa(k.id);
  UPDATE ml.contatos x SET robo_seguidas = 0, robo_ultima_entrada = NULL WHERE x.id = k.id AND x.robo_seguidas <> 0;
  IF NOT v_tinha THEN RETURN false; END IF;
  UPDATE ml.contatos x SET so_robo_em = NULL
  WHERE x.so_robo_em IS NOT NULL
    AND (x.id = k.id OR x.numero_hmac = k.numero_hmac OR (k.pessoa_id IS NOT NULL AND x.pessoa_id = k.pessoa_id));
  -- Os retornos que o robô parou voltam, menos onde o Jean pediu para parar (a marca parados_pelo_jean_em, DEC-385):
  -- esses só tiram a marca do robô e continuam parados. Valem as relações do contato, de todo contato com o mesmo número
  -- (com ficha no CRM ou sem) e das fichas desses contatos (DEC-385).
  -- Na missão que só responde (DEC-646), eles também não voltam: fica a parada do Jean.
  FOR r IN SELECT rl.id, rl.parados_pelo_jean_em IS NOT NULL AS jean_parou,
             COALESCE((SELECT mi.so_responde FROM ml.missoes mi WHERE mi.id = ml.missao_dos_retornos(rl.id)), false) AS so_responde
           FROM ml.relacoes rl
           WHERE rl.parados_por_robo_em IS NOT NULL
             AND (rl.contato_id IN (SELECT x.id FROM ml.contatos x WHERE x.id = k.id OR x.numero_hmac = k.numero_hmac)
                  OR rl.pessoa_id IN (SELECT x.pessoa_id FROM ml.contatos x
                                      WHERE x.pessoa_id IS NOT NULL AND (x.id = k.id OR x.numero_hmac = k.numero_hmac)))
  LOOP
    IF r.jean_parou THEN
      UPDATE ml.relacoes SET parados_por_robo_em = NULL WHERE id = r.id;
    ELSIF r.so_responde THEN
      UPDATE ml.relacoes SET parados_por_robo_em = NULL, parados_pelo_jean_em = now() WHERE id = r.id;
    ELSE
      UPDATE ml.relacoes SET retornos_parados = false, parados_por_robo_em = NULL WHERE id = r.id;
      PERFORM ml.agendar_retorno(r.id);
    END IF;
  END LOOP;
  RETURN true;
END
$function$;
