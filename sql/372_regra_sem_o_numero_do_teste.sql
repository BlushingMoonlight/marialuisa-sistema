-- 372_regra_sem_o_numero_do_teste.sql — A regra nao_inventa da Revisora sem os dias do teste, que são da RXSync (DEC-632, travado; ADR 0026).
-- Quem usa: o 24 (o juiz). Pode rodar de novo: sim. Apaga dado: não. Muda dado: só o texto desta regra. Nada sai e nada liga.
-- O que é: o mesmo texto do sql/266, com "o teste grátis" no lugar do número de dias; o número o juiz lê nos fatos da marca.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

UPDATE ml.revisora_regras SET texto = 'A mensagem não inventa empresa, CNPJ, pessoa, cliente, fato, preço, prazo nem a origem do contato. O que está nos fatos oficiais, no manual, no conhecimento, no briefing ou em "De onde este contato veio" não é invenção (o site, quem ela é, o preço público, o teste grátis, de onde veio o número; sem origem escrita, do Google).'
WHERE regra = 'nao_inventa';
