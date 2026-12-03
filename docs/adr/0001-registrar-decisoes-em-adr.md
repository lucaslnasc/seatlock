# 0001. Registrar decisões de arquitetura em ADR

- **Status:** Aceito
- **Data:** 2026-12-02

## Contexto

O SeatLock é um projeto de portfólio que precisa ser defensável em entrevista. Decisões técnicas (por que Redis para a trava, por que `Showtime` e não `Session`, por que monólito modular) precisam estar escritas com o motivo, e não só no código ou na memória de quem decidiu.

As decisões iniciais D1–D8 já estão registradas em `docs/dominio-e-planejamento.md`, junto das regras de negócio que as justificam.

## Decisão

Decisões relevantes de arquitetura, tecnologia ou processo passam a ser registradas como ADR em `docs/adr/`, um arquivo por decisão, numerado em sequência (`NNNN-titulo-em-kebab-case.md`) e seguindo o modelo `0000-template.md`.

As decisões D1–D8 permanecem em `docs/dominio-e-planejamento.md` e não são migradas. Novas decisões começam no ADR 0002.

Um ADR aceito não é reescrito: se a decisão mudar, cria-se um novo ADR que substitui o anterior, e o status do antigo passa a "Substituído por".

## Alternativas consideradas

- **Só o documento de domínio:** funciona para poucas decisões, mas vira um arquivo longo, sem histórico claro de quando e por que cada decisão mudou.
- **Migrar D1–D8 para ADRs agora:** duplicaria conteúdo já revisado e separaria as decisões das regras de negócio que as explicam, sem ganho prático.

## Consequências

- Cada decisão nova tem um lugar fixo e um formato previsível (contexto, decisão, alternativas, consequências).
- O histórico de mudanças de decisão fica visível no próprio repositório.
- Há dois lugares de consulta: D1–D8 no documento de domínio e o restante em `docs/adr/`.
