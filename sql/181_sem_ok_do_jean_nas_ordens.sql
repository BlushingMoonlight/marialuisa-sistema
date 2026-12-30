-- 181_sem_ok_do_jean_nas_ordens.sql — Sai o valor ok_do_jean da lista de comandos das ordens que esperam o "pode"
-- (DEC-398; completa a DEC-394 e a DEC-395; trava 29).
--
-- O que é: o comando ok_do_jean (o "pode" do Jean a um PR de risco alto da rodada diária) ficou sem quem o crie ou leia
--   desde o sql/178 (as funções) e o sql/179 (a tabela dos PRs); só o valor ficou na CHECK de ml.ordens_pendentes,
--   porque as ordens antigas guardavam esse comando. Antes deste arquivo, a busca por ok_do_jean em sql/, n8n/,
--   scripts/ e testes/ só achou os SQL antigos já aplicados (o 099, o 100, o 104 e o 134, que só repetiu a lista), o
--   178 e o 179 (que tiram o resto) e os testes que conferem que ele saiu.
--   1. Apaga só as ordens com o comando ok_do_jean (velhas: vencidas em 15 minutos, nada as cria desde o sql/178).
--   2. Refaz a CHECK com a lista da main (a do sql/134), sem o ok_do_jean.
-- Quem usa: a CHECK vale para quem grava ordens (a ml.criar_ordem_pendente, pelo 17 e pelo 22); nenhum deles usa o valor.
-- Pode rodar de novo: sim. O DELETE não acha nada na segunda vez, e a CHECK só é refeita se ainda tiver o valor
--   (se o sql/099 rodar de novo, ele põe o valor de volta, e este arquivo, que roda depois, tira de novo).
-- Apaga dado: sim, só as ordens com o comando ok_do_jean, com o ok do Jean (11/12/2026, 13h11) e o snapshot da
--   Hostinger do dia.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- 1. As ordens velhas com o comando que sai, e só elas.
DELETE FROM ml.ordens_pendentes WHERE comando = 'ok_do_jean';

-- 2. A lista do sql/134, sem o ok_do_jean.
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'ml.ordens_pendentes'::regclass AND conname = 'ordens_pendentes_comando_check')
     OR EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'ml.ordens_pendentes'::regclass AND conname = 'ordens_pendentes_comando_check'
                  AND pg_get_constraintdef(oid) LIKE '%ok_do_jean%') THEN
    ALTER TABLE ml.ordens_pendentes DROP CONSTRAINT IF EXISTS ordens_pendentes_comando_check;
    ALTER TABLE ml.ordens_pendentes ADD CONSTRAINT ordens_pendentes_comando_check
      CHECK (comando IN ('criar_missao','aprovar_lote','nao_responder','retomar_missao','encerrar_missao',
                         'desligar_parar_tudo','mudar_janela','esquecer','tirar_material','liberar_contato','mudar_touch_point',
                         'soltar_mensagem'));
  END IF;
END
$do$;

COMMENT ON COLUMN ml.ordens_pendentes.comando IS 'O comando pedido (a lista da CHECK; o ok_do_jean saiu no sql/181, DEC-398).';
