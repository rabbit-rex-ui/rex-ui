abstract final class Env {
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:8080',
  );

  /// Endereço do ERP web (`rex-web`), sem caminho. O botão "Delivery" abre os
  /// pedidos nele. Em release é obrigatório informar, com `https`
  /// (ver `ErpWeb`). O padrão é o `rex-web` em dev com `--web-port 5000`.
  static const erpWebUrl = String.fromEnvironment(
    'ERP_WEB_URL',
    defaultValue: 'http://localhost:5000',
  );

  /// Caminho do `root_ca.crt` da CA de **desenvolvimento** da infra (ex.:
  /// `C:\ETC\D\rex-stepca\out\root_ca.crt`). Vazio = só as raízes do
  /// Windows. Aceito só em debug/profile: o build de release se recusa a subir
  /// com ele (ver `TlsConfianca`). O arquivo fica FORA do repositório.
  static const devRootCa = String.fromEnvironment('DEV_ROOT_CA');

  /// Caixa físico PDV-01 (cx_cash_registers.id) — valor do Swagger.
  static const cashRegisterId = String.fromEnvironment(
    'CASH_REGISTER_ID',
    defaultValue: 'd636bba3-0bdb-35e0-90f9-713b04d19ce8',
  );

  /// Depósito default. ⚠️ NÃO reconfirmado neste lote — confirme com
  /// `SELECT id FROM stk_warehouses`. A venda usa isto; se errado → 422.
  static const defaultWarehouseId = String.fromEnvironment(
    'DEFAULT_WAREHOUSE_ID',
    defaultValue: '4ef956c0-4b83-3764-aad8-27527406da60',
  );

  // Credenciais de dev (até existir tela de login). Em produção, nunca commitar.
  static const devLoginCode = String.fromEnvironment(
    'DEV_LOGIN_CODE',
    defaultValue: '10000003',
  );
  static const devPassword = String.fromEnvironment(
    'DEV_PASSWORD',
    defaultValue: 'Dev@12345',
  );

  static const openingFloat = 125.40;
}
