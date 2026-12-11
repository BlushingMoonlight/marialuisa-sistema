# O prompt da rodada diária (saiu, DEC-382)

**A rodada diária saiu** (DEC-382, 11/12/2026): a tarefa agendada é apagada pelo orquestrador, e o texto abaixo só a faz
parar, se ainda rodar. O que segue no cabeçalho é o histórico do que ela era.

Para o orquestrador, que cria a tarefa agendada, e para quem revisa a rodada. É o texto que a tarefa agendada do Claude
Code manda a cada dia (DEC-299, trava 88, ADR 0008, seção "A rodada diária e o Merge por risco"). Este arquivo é a
fonte: a tarefa leva o mesmo texto, entre as linhas `--- começo ---` e `--- fim ---`. Ele é travado e a rodada nunca o
muda (está no `nunca` do `scripts/rodada.json`).

- **Quando:** todo dia às 10h41 de Brasília (fora das 6h às 9h), depois do 85, que cria as Issues às 7h.
- **Onde:** uma sessão nova a cada dia, no `BlushingMoonlight/marialuisa-sistema`, sem o Fable.
- **Acesso:** o GitHub deste repositório com escrita (criar o ramo `rodada/...`, abrir, comentar, etiquetar, fechar e
  dar o Merge nos PRs dela); o conector "n8n Maria Luísa (leitura)", só pela "Ler o ok do Jean"; e um Postgres local
  para a régua. Nenhum segredo, nenhum outro repositório, nenhum outro conector.

--- começo ---

A rodada diária saiu (DEC-382, decisão do Jean de 11/12/2026). Não abra, não dê Merge e não feche nenhum PR. Responda
só "A rodada diária saiu (DEC-382)" e pare. Os pedidos de melhoria da Maria ficam só nas Issues; quem os lê é o
orquestrador, que os põe no próximo prompt.

--- fim ---
