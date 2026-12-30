# Jurídico: a base legal da prospecção

Os documentos jurídicos da Maria Luísa: os testes de legítimo interesse de cada nicho da prospecção e o desenho do
registro de cada contato (LGPD, art. 37). Para o Jean, que fez a revisão jurídica (DEC-218, DEC-339), e para quem constrói a
prospecção (`docs/fluxo/prospeccao.md`).

**Os testes das clínicas e da arquitetura foram revistos e aprovados pelo Jean em 09/12/2026, como estavam** (DEC-339).
Os de design de interiores e de construtoras e incorporadoras (AVX) e a versão `2026-12-v3` do de arquitetura foram
aprovados pelo Jean em 17/12/2026, como estavam (DEC-464); os dois primeiros, confirmados em 22/12/2026. A versão de 29/12/2026 de cada
um diz a prospecção como ela é, a missão que só sai com o "pode" do Jean, com o número da busca ou da lista dele (DEC-617). Um teste novo é proposta do Claude até o Jean conferir e
assinar (DEC-218). Nenhum é parecer de advogado.

## Os documentos

| Documento | O que responde |
| --- | --- |
| [legitimo-interesse-clinicas.md](legitimo-interesse-clinicas.md) | O teste de legítimo interesse do nicho das clínicas (RXSync) |
| [legitimo-interesse-arquitetura.md](legitimo-interesse-arquitetura.md) | O teste de legítimo interesse do nicho dos escritórios de arquitetura (AVX) |
| [legitimo-interesse-design-de-interiores.md](legitimo-interesse-design-de-interiores.md) | O teste de legítimo interesse do nicho dos escritórios de design de interiores (AVX) |
| [legitimo-interesse-construtoras.md](legitimo-interesse-construtoras.md) | O teste de legítimo interesse do nicho das construtoras e incorporadoras (AVX) |

## O modelo

Os testes seguem o Anexo II ("Modelo de teste simplificado") do guia orientativo de legítimo interesse da ANPD,
de fevereiro de 2024, conferido em 03/12/2026 na cópia publicada pelo TCE-PB (páginas 45 a 52): o cabeçalho (a
operação, a data, as atualizações, quem preencheu, os dados, a finalidade e a hipótese legal), a Parte 1
(finalidade), a Parte 2 (necessidade), a Parte 3 (balanceamento e salvaguardas) e a conclusão. As perguntas de cada
parte são as do guia; as respostas são as daqui. O modelo da ANPD não é obrigatório, e o guia aceita adaptações.

Regras para escrever um teste novo:
- **um teste por nicho** (o guia pede um teste por finalidade);
- **cada teste tem uma versão** (`AAAA-MM-vN`); mudou o teste, sobe a versão;
- **sem dado de verdade:** nenhum nome de empresa, pessoa, número ou CNPJ.

## O registro de cada contato (art. 37)

O que o banco guarda de cada contato da prospecção. O diário de bordo (DEC-217, DEC-232) já guarda as mensagens de
cada lado, sem o texto, e o apelido:

| Campo | O que é |
| --- | --- |
| origem | de onde veio o número (o Google Maps, pela busca do 07, ou o Jean, que o passou) e a data |
| base legal | o legítimo interesse (art. 7º, IX) |
| mensagens | quantas e quando, de cada lado, sem o texto |
| opt-out | se pediu para sair e quando |
| cópias de segurança | o banco inteiro, no servidor dela: a própria por 8 dias (na casa nova, DEC-624) e a da VPS por até 20; o que foi apagado sai de todas em até 28 dias, e quem saiu ou foi esquecido não volta com a cópia própria (DEC-625) |

Quando a pessoa pede para sair ou o Jean manda esquecer (DEC-142), o registro fica só com o que prova que o pedido foi
atendido, e a ligação com o apelido do diário é apagada na hora.
