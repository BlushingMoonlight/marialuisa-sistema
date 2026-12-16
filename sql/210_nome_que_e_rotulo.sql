-- 210_nome_que_e_rotulo.sql — O nome que é rótulo nunca vira nome do contato (DEC-449, trava 134).
-- Quem usa: todo caminho que grava o nome de um contato (o 93, pela ml.api_evento_da_pessoa e as outras entradas do
--   site; o 20 e o 21); o 21 manda à IA o nome do contato, e o 30 diz o nome no aviso ao Jean.
-- Pode rodar de novo: sim. CREATE OR REPLACE, DROP ... IF EXISTS antes de cada CREATE TRIGGER e da restrição.
-- Apaga dado: não apaga linha. Troca por vazio o nome dos contatos que é só o texto fixo do banco ou um rótulo
--   (nenhum nome de verdade sai): o nome da pessoa no CRM (ml.pessoas) fica como está.
--
-- O que é: em 16/12/2026, um lead da RXSync que não deu nome no site virou um contato com o nome fixo do banco ("Quem
--   deixou o telefone no site da RXSync", sql/146). Os avisos e o pedido à IA usam o primeiro nome do contato, e saiu
--   "Quem" como se fosse o nome dela: no aviso ao Jean e no "O primeiro nome da pessoa" que vai à IA (que poderia chamar
--   a pessoa de "Quem"). Agora:
--   1. ml.nome_e_rotulo(texto): verdadeiro para o vazio (sem letra nenhuma, em qualquer alfabeto), o texto fixo do banco ("Quem deixou o telefone...") e os
--      rótulos de formulário ("Quem", "Nome", "Seu nome", "Não informado"...).
--   2. O nome do contato pode ser vazio (era de 1 a 200 letras): vazio quer dizer "sem nome".
--   3. O gatilho zz_contato_sem_rotulo (o último dos BEFORE, depois do crm_ligar_pessoa, que cria a pessoa do CRM com o
--      nome fixo de antes) troca o rótulo por vazio em todo INSERT e UPDATE do nome. Vale para todos os caminhos que
--      gravam o contato, sem mexer em cada um.
--   4. Os contatos que já estão com um rótulo no nome ficam com o nome vazio (o lead de 16/12 e os de antes).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.nome_e_rotulo(p_nome text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O vazio só é rótulo quando o texto original não tem letra nenhuma: o ml.nome_para_juntar só guarda [a-z0-9 ], e um
  -- nome em outro alfabeto (Иван, 李明, محمد) daria vazio. A conferência tira só espaço, algarismo e pontuação ASCII, sem
  -- depender do locale do banco (no locale C, o [[:alpha:]] não pega letra fora do ASCII).
  SELECT (t IS NULL AND regexp_replace(COALESCE(p_nome, ''), '[[:space:]0-9!-/:-@\[-`{-~]', '', 'g') = '')
      OR t LIKE 'quem deixou o telefone%'
      OR t = ANY (ARRAY['quem', 'nome', 'seu nome', 'nome completo',
                        'sem nome', 'nao informado', 'nao informou', 'desconhecido', 'anonimo', 'usuario', 'visitante'])
  FROM (SELECT ml.nome_para_juntar(p_nome) AS t) x;
$fn$;
COMMENT ON FUNCTION ml.nome_e_rotulo(text) IS 'O nome que não é nome (DEC-449, trava 134): o vazio (sem letra nenhuma, em qualquer alfabeto), o texto fixo do banco para quem não deu nome ("Quem deixou o telefone no site da ...") e os rótulos de formulário ("Quem", "Nome", "Não informado"...). O gatilho zz_contato_sem_rotulo troca por vazio; o 30 faz a mesma conferência no aviso.';
REVOKE ALL ON FUNCTION ml.nome_e_rotulo(text) FROM PUBLIC;

-- O nome vazio quer dizer "sem nome" (era de 1 a 200 letras, sql/002).
ALTER TABLE ml.contatos DROP CONSTRAINT IF EXISTS contatos_nome_check;
ALTER TABLE ml.contatos DROP CONSTRAINT IF EXISTS contatos_nome_tamanho;
ALTER TABLE ml.contatos ADD CONSTRAINT contatos_nome_tamanho CHECK (length(nome) <= 200);
COMMENT ON COLUMN ml.contatos.nome IS 'O nome do contato, texto de terceiro (o que a pessoa escreveu no site, o do WhatsApp, o do Google Maps); vazio quando ela não deu nome: um rótulo nunca fica aqui (DEC-449, trava 134).';

CREATE OR REPLACE FUNCTION ml.contato_sem_rotulo()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.nome IS NOT NULL AND NEW.nome <> '' AND ml.nome_e_rotulo(NEW.nome) THEN
    NEW.nome := '';
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.contato_sem_rotulo() IS 'Gatilho de ml.contatos (DEC-449, trava 134): o nome que é rótulo (ml.nome_e_rotulo) vira vazio, em todo caminho que grava o contato.';
REVOKE ALL ON FUNCTION ml.contato_sem_rotulo() FROM PUBLIC;

-- "zz": os gatilhos BEFORE rodam em ordem alfabética, e este vem depois do crm_ligar_pessoa e do contatos_marca.
DROP TRIGGER IF EXISTS zz_contato_sem_rotulo ON ml.contatos;
CREATE TRIGGER zz_contato_sem_rotulo BEFORE INSERT OR UPDATE OF nome ON ml.contatos
  FOR EACH ROW EXECUTE FUNCTION ml.contato_sem_rotulo();

-- Os contatos que já estão com um rótulo no nome (o lead de 16/12, "Quem deixou o telefone no site da RXSync", e o
-- nome "Quem" sozinho): o nome fica vazio. Nenhum nome de verdade é tocado.
UPDATE ml.contatos SET nome = '' WHERE nome <> '' AND ml.nome_e_rotulo(nome);
