/// Códigos de roteamento de BusinessRuleFailure.code (guia §3.3 / §6).
///
/// Origem do `code` (ver `ApiClient`): o `code` do corpo quando existe (valor
/// literal, ex.: `acesso_negado`); senão o sufixo do `type` em UPPER_SNAKE
/// (ex.: `…/venda-bloqueada` → `VENDA_BLOQUEADA`). O texto do `detail` nunca
/// decide — é para humanos e pode mudar (respostas do backend v1, §7/§8).
abstract final class FailureCodes {
  /// 409 da venda com caixa bloqueado pelo teto Imediata (§6.3). Vem do
  /// `type` `…/venda-bloqueada` (não existe `…/caixa-bloqueado`).
  static const caixaBloqueado = 'VENDA_BLOQUEADA';

  /// 409 sem `code` nem `type` reconhecível.
  static const conflito = 'CONFLITO';

  static const semPermissao = 'SEM_PERMISSAO'; // 403 sem code nem type
  static const regraNegocio = 'REGRA_NEGOCIO'; // 422 fallback

  /// 403 por falta de permissão, venha com `code` (`acesso_negado`) ou não.
  /// Use em vez de comparar com as duas constantes em cada tela.
  static bool ehFaltaDePermissao(String code) =>
      code == acessoNegado || code == semPermissao;

  // ── Segurança (401/403 em problem+json, guia fiscal v2.2 §6.4). `code`
  //    LITERAL do corpo. ──
  /// 401: token ausente, inválido ou expirado. O `ApiClient` converte em
  /// `NetworkFailure(statusCode: 401)` — o mesmo sinal de sessão expirada de
  /// sempre.
  static const naoAutenticado = 'nao_autenticado';
  static const acessoNegado = 'acesso_negado'; // 403: papel sem a permissão

  // ── Login e sessão (/auth), guia fiscal v2.4 §6.4. `code` LITERAL. ──
  /// 401 no login: login ou senha errados, login inexistente E conta travada
  /// por tentativas — sem distinção, de propósito (dizer "bloqueada" só para
  /// a senha certa revelaria a senha). Também a senha atual errada na troca
  /// de senha. NÃO é sessão expirada.
  static const credenciaisInvalidas = 'credenciais_invalidas';

  /// 403: bloqueio pelo administrador (só aparece com a senha certa). O antigo
  /// `conta_bloqueada_temporariamente` deixou de existir na v2.4.
  static const contaBloqueada = 'conta_bloqueada';
  static const semTenantAtivo = 'sem_tenant_ativo'; // 403: sem vínculo
  /// 401: refresh vencido, revogado ou reusado. Como `nao_autenticado`, é
  /// sessão inválida (guia de integração, "Erros de login e sessão").
  static const refreshInvalido = 'refresh_invalido';

  /// 401 que significa sessão inválida (renovar ou voltar ao login). Qualquer
  /// outro `code` em 401 é credencial errada. Sem `code` (corpo vazio, legado)
  /// também conta como sessão.
  static bool ehSessaoInvalida(String? code) =>
      code == null || code == naoAutenticado || code == refreshInvalido;

  // ── Ativação de terminal (POST /devices/activate) — respostas do backend,
  //    ativação mTLS v1 §4. `code` LITERAL do corpo. Os erros próprios da
  //    ativação usam `type` URN (`urn:rex:device-enroll:…`), que NÃO vira
  //    code pelo sufixo — roteie sempre pelo `code`. ──
  /// 404: token inexistente, já usado OU expirado (colapsados de propósito,
  /// anti-enumeração). Não existe 410. O `ApiClient` entrega 404 como
  /// `NotFoundFailure`; o repositório da ativação o converte neste code.
  static const enrollmentInvalid = 'enrollment_invalid';

  /// 409: o caixa já tem terminal ativo. O token NÃO é consumido — depois de
  /// revogar o terminal antigo, dá para repetir com o mesmo token (30 min).
  static const registerAlreadyActive = 'register_already_active';

  /// 409: a chave já foi registrada para outro terminal (bloqueio permanente
  /// da fingerprint). Token não consumido. Exige chave nova.
  static const deviceFingerprintConflict = 'device_fingerprint_conflict';

  /// 400: qualquer problema de CSR (malformado, assinatura, algoritmo, recusa
  /// da CA) — não se distinguem por code; o `detail` é só para o log.
  static const deviceKeyInvalid = 'device_key_invalid';

  /// 400: `csrPem`/`enrollmentToken` ausente ou acima do tamanho.
  static const requisicaoInvalida = 'requisicao_invalida';

  /// 400: corpo que não é JSON válido.
  static const jsonInvalido = 'json_invalido';

  /// 503: CA indisponível. Seguro repetir com o MESMO token (a assinatura
  /// acontece antes de consumi-lo). O `ApiClient` entrega 503 como
  /// `NetworkFailure(statusCode: 503)`; o repositório o converte neste code.
  static const certificateAuthorityUnavailable =
      'certificate_authority_unavailable';

  /// LOCAL (não vem do backend): a resposta 201 da ativação não passou na
  /// conferência do front — fingerprint diferente da chave local, certificado
  /// de outra chave, cadeia que não emitiu o certificado ou PEM ilegível.
  /// Nada é gravado.
  static const ativacaoRespostaInvalida = 'ATIVACAO_RESPOSTA_INVALIDA';

  // ── Assumir caixa (cx.takeover) — contrato §8. `code` LITERAL do corpo de
  //    erro tipado (NÃO normalizar para UPPER_SNAKE). ──
  static const cxTakeoverSegregation = 'segregation';
  static const cxTakeoverJustificationRequired = 'justification-required';
  static const cxTakeoverSessionInvalid = 'session-invalid';
  static const cxTakeoverReasonNoteRequired = 'reason-note-required';
  static const cxTakeoverInvalidRequest = 'invalid-request';

  // ── Fechamento de caixa (cx.close) — contrato §7.4. `code` LITERAL do corpo
  //    tipado. ──
  static const closeJustificationRequired =
      'close-justification-required'; // 422
  static const closeApprovalRequired = 'close-approval-required'; // 422
  static const closeSegregation = 'close-segregation'; // 422
  static const stepupInvalidCredential = 'stepup-invalid-credential'; // 401
  static const stepupLocked = 'stepup-locked'; // 403
  static const stepupDenied = 'stepup-denied'; // 403
  static const closeApprovalUnavailable =
      'close-approval-unavailable'; // 501 (dev)

  // ── Supervisor na anulação de item (POST /pdv/itens/anular): mesma situação
  //    dos stepup-* acima, com outros nomes (respostas da contingência v2
  //    §5.2). ──
  static const stepupCredencialInvalida = 'stepup_credencial_invalida'; // 401
  static const stepupBloqueado = 'stepup_bloqueado'; // 403
  static const stepupNegado = 'stepup_negado'; // 403

  // ── Idempotency-Key (respostas do catálogo local v2 §3.3). ──
  /// 409: a primeira chamada com a chave ainda não terminou. O resultado é
  /// desconhecido: esperar e repetir com a MESMA chave.
  static const idempotencyInProgress = 'idempotency_in_progress';

  /// 422: a chave já foi usada com outro corpo. Não é regra de negócio: algo
  /// já pode ter sido gravado com ela.
  static const idempotencyKeyReuse = 'idempotency_key_reuse';

  /// 409: a venda já está registrada. Tratar como enviada.
  static const vendaJaRegistrada = 'venda_ja_registrada';

  // ── Movimento de caixa / sangria (POST /pdv/caixas/{id}/movimentos) —
  //    contrato v3 §3.8. `code` LITERAL do corpo tipado (NÃO normalizar).
  //    Os stepup-* (401/403) acima são COMPARTILHADOS com o fechamento —
  //    a credencial de supervisor entra no corpo do mesmo jeito. ──
  static const sessionClosed = 'session-closed'; // 409 (sessão já fechada)
  static const movementIdempotencyConflict =
      'movement-idempotency-conflict'; // 409 antigo; hoje: idempotencyKeyReuse
  static const movementReasonRequired =
      'movement-reason-required'; // 422 (WITHDRAWAL sem reason)
  static const movementSupervisorRequired =
      'movement-supervisor-required'; // 403 (saída Imediata/4-olhos sem fiscal)
  static const movementSegregation =
      'movement-segregation'; // 403 (fiscal = operador no step-up)
  static const movementExceedsCash =
      'movement-exceeds-cash'; // 422 (saída acima do dinheiro em caixa)
  static const invalidArgument =
      'invalid-argument'; // 422 (destino em movimento não-WITHDRAWAL)
  static const destinoNaoHabilitado =
      'destino-nao-habilitado'; // 422 (destino fora da lista do tenant)
  static const validationFailed =
      'validation-failed'; // 422 (amount ≤ 0) / 400 (corpo malformado)

  // ── Pedido de delivery (/pdv/pedidos) — guia §5. O ProblemDetail NÃO traz
  //    `code`, só `type`; o ApiClient deriva o code via `_codeFromType`
  //    (type → UPPER_SNAKE, último segmento). Portanto estes valores DEVEM ser
  //    o UPPER_SNAKE do sufixo do type — não são literais de corpo. ──
  static const pedidoTransicaoInvalida =
      'TRANSICAO_INVALIDA'; // 409 (estado mudou → recarregar)
  static const pedidoExpedicaoBloqueada =
      'EXPEDICAO_BLOQUEADA'; // 409 (nota não autorizada → tentar de novo)
  static const pedidoInvalido =
      'PEDIDO_INVALIDO'; // 422 (regra de negócio, ex.: concluir sem forma)

  // ── Notas fiscais (/fis/notas) — guia fiscal v2.0 §6. Mesma regra do
  //    delivery: UPPER_SNAKE do sufixo do `type` (sem `code` no corpo). 403 é
  //    o `acessoNegado` acima. 404 vira NotFoundFailure e 400 vira
  //    ValidationFailure. ──
  static const vendaSemPedidoDeNota = 'VENDA_SEM_PEDIDO_DE_NOTA'; // 409
  static const notaFiscalAtivaExistente = 'NOTA_FISCAL_ATIVA_EXISTENTE'; // 409
  static const configuracaoFiscalAusente = 'CONFIGURACAO_FISCAL_AUSENTE'; // 422
  static const notaNaoCancelavel = 'NOTA_NAO_CANCELAVEL'; // 409
  static const transicaoNotaInvalida = 'TRANSICAO_NOTA_INVALIDA'; // 409
  static const prazoCancelamentoExpirado =
      'PRAZO_CANCELAMENTO_EXPIRADO'; // 422 (prazo local ou cStat 501)
  static const mercadoriaJaCirculou = 'MERCADORIA_JA_CIRCULOU'; // 422
  static const cancelamentoRejeitadoSefaz =
      'CANCELAMENTO_REJEITADO_SEFAZ'; // 422 (outra recusa da SEFAZ)

  /// 503 (em `NetworkFailure.code`): a cota da Focus acabou e NADA foi
  /// enviado. Repetir depois do `Retry-After` é seguro; o cancelamento não
  /// fica "em andamento" (guia de integração, "Notas fiscais").
  static const provedorFiscalSemCota = 'PROVEDOR_FISCAL_SEM_COTA';

  /// 503 (em `NetworkFailure.code`): provedor fora do ar. O resultado pode
  /// ser incerto — no cancelamento, ele fica em andamento (guia fiscal §8.4).
  static const provedorFiscalIndisponivel = 'PROVEDOR_FISCAL_INDISPONIVEL';

  // ── Transporte — código LOCAL (não vem do servidor). ──
  /// Handshake TLS recusado pelo app: o certificado do servidor não encadeia
  /// numa raiz confiável. Não é falta de rede; repetir não resolve.
  static const tlsServidorNaoConfiavel = 'TLS_SERVIDOR_NAO_CONFIAVEL';

  // ── Impressão fiscal — códigos LOCAIS (não vêm do backend). ──
  /// Terminal sem térmica escolhida no diálogo "Impressoras".
  static const impressoraNaoConfigurada = 'IMPRESSORA_NAO_CONFIGURADA';

  /// Nota não autorizada ou com cancelamento em andamento (guia §9.4).
  static const notaNaoImprimivel = 'NOTA_NAO_IMPRIMIVEL';
}
