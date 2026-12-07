import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lembrebem/backend/cuidador_api.dart';
import 'package:lembrebem/backend/telefone_whatsapp.dart';
import 'package:lembrebem/telas/tela_cadastro_cuidador.dart';
import 'package:lembrebem/telas/tela_cuidador_painel.dart';
import 'package:lembrebem/widgets/componentes.dart';

class _CuidadorMemoria extends CuidadorApi {
  String nome = 'Cuidador Teste';
  String? telefone = '5545999991234';
  String? registro = 'COREN-SP 123456';
  String email = 'cuidador@example.invalid';
  String? emailPendente;
  bool falharPerfil = false;
  bool falharEmail = false;
  bool confirmarEmailNaHora = false;
  final perfisEnviados = <Map<String, dynamic>>[];
  final emailsEnviados = <String>[];

  Map<String, dynamic> get perfil => {
    'id': 'cuidador',
    'nome': nome,
    'telefone': telefone,
    'registro_profissional': registro,
    'email': email,
    'email_pendente': emailPendente,
  };

  @override
  Future<Map<String, dynamic>?> buscarCuidadorAtual() async => perfil;

  @override
  Future<List<Map<String, dynamic>>> listarPacientes() async => [];

  @override
  Future<Map<String, dynamic>> atualizarPerfil({
    required String nome,
    required String telefone,
    String? registroProfissional,
  }) async {
    perfisEnviados.add({
      'nome': nome,
      'telefone': telefone,
      'registro_profissional': registroProfissional,
    });
    if (falharPerfil) throw StateError('Falha simulada');
    this.nome = nome.trim();
    this.telefone = normalizarTelefoneWhatsApp(telefone);
    final valor = registroProfissional?.trim();
    registro = valor == null || valor.isEmpty ? null : valor;
    return perfil;
  }

  @override
  Future<Map<String, dynamic>> verificarAlteracaoEmail() async => {
    'email': email,
    'email_pendente': emailPendente,
  };

  @override
  Future<Map<String, dynamic>> solicitarAlteracaoEmail({
    required String email,
  }) async {
    emailsEnviados.add(email);
    if (falharEmail) throw StateError('Falha simulada');
    final novoEmail = email.trim().toLowerCase();
    if (confirmarEmailNaHora) {
      this.email = novoEmail;
      emailPendente = null;
    } else {
      emailPendente = novoEmail;
    }
    return {'email': this.email, 'email_pendente': emailPendente};
  }
}

void main() {
  void configurarTela(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  Finder campo(String nome) => find.descendant(
    of: find.byKey(Key(nome)),
    matching: find.byType(TextFormField),
  );

  String valor(WidgetTester tester, String nome) =>
      tester.widget<TextFormField>(campo(nome)).controller!.text;

  Future<void> clicar(WidgetTester tester, String texto) async {
    final alvo = find.text(texto);
    await tester.ensureVisible(alvo);
    await tester.tap(alvo);
    await tester.pumpAndSettle();
  }

  Future<void> digitar(WidgetTester tester, String nome, String texto) async {
    final alvo = campo(nome);
    await tester.ensureVisible(alvo);
    await tester.enterText(alvo, texto);
  }

  Future<void> abrirPerfil(WidgetTester tester, _CuidadorMemoria api) async {
    configurarTela(tester);
    await tester.pumpWidget(
      MaterialApp(home: TelaCuidadorPainel(cuidadorApi: api)),
    );
    await tester.pumpAndSettle();
    await clicar(tester, 'Meu Perfil');
  }

  testWidgets('Perfil edita nome, WhatsApp e registro preservando DDI', (
    tester,
  ) async {
    final api = _CuidadorMemoria()..telefone = '12025550123';
    await abrirPerfil(tester, api);
    expect(campo('perfil-cuidador-nome'), findsNothing);
    await clicar(tester, 'Editar perfil');
    expect(valor(tester, 'perfil-cuidador-nome'), 'Cuidador Teste');
    expect(valor(tester, 'perfil-cuidador-telefone'), '+12025550123');
    expect(valor(tester, 'perfil-cuidador-registro'), 'COREN-SP 123456');
    await digitar(tester, 'perfil-cuidador-nome', 'Cuidadora Atualizada');
    await digitar(tester, 'perfil-cuidador-telefone', '+1 202-555-0456');
    await digitar(tester, 'perfil-cuidador-registro', 'COREN-SP 654321');
    await clicar(tester, 'Salvar alterações');
    expect(api.nome, 'Cuidadora Atualizada');
    expect(api.telefone, '12025550456');
    expect(api.registro, 'COREN-SP 654321');
    expect(api.perfisEnviados, hasLength(1));
    expect(api.emailsEnviados, isEmpty);
    expect(campo('perfil-cuidador-nome'), findsNothing);
    expect(find.text('Cuidadora Atualizada'), findsWidgets);
  });

  testWidgets('Cancelar restaura os dados do perfil sem salvar', (
    tester,
  ) async {
    final api = _CuidadorMemoria();
    await abrirPerfil(tester, api);
    await clicar(tester, 'Editar perfil');
    await digitar(tester, 'perfil-cuidador-nome', 'Nome descartado');
    await digitar(tester, 'perfil-cuidador-telefone', '45988884321');
    await digitar(tester, 'perfil-cuidador-registro', 'Outro registro');
    await clicar(tester, 'Cancelar');
    expect(api.perfisEnviados, isEmpty);
    expect(campo('perfil-cuidador-nome'), findsNothing);
    await clicar(tester, 'Editar perfil');
    expect(valor(tester, 'perfil-cuidador-nome'), 'Cuidador Teste');
    expect(valor(tester, 'perfil-cuidador-telefone'), '+5545999991234');
    expect(valor(tester, 'perfil-cuidador-registro'), 'COREN-SP 123456');
  });

  testWidgets('Perfil exige nome e WhatsApp para salvar', (tester) async {
    final api = _CuidadorMemoria();
    await abrirPerfil(tester, api);
    await clicar(tester, 'Editar perfil');
    await digitar(tester, 'perfil-cuidador-nome', ' ');
    await digitar(tester, 'perfil-cuidador-telefone', '');
    await clicar(tester, 'Salvar alterações');
    expect(api.perfisEnviados, isEmpty);
    expect(find.text('Informe seu nome.'), findsOneWidget);
    expect(find.text('Informe seu telefone com WhatsApp.'), findsOneWidget);
    expect(campo('perfil-cuidador-nome'), findsOneWidget);
  });

  testWidgets('Cuidador pode remover o registro profissional opcional', (
    tester,
  ) async {
    final api = _CuidadorMemoria();
    await abrirPerfil(tester, api);
    await clicar(tester, 'Editar perfil');
    await digitar(tester, 'perfil-cuidador-registro', '');
    await clicar(tester, 'Salvar alterações');
    expect(api.registro, isNull);
    expect(api.perfisEnviados, hasLength(1));
  });

  testWidgets(
    'Cuidador antigo abre a edição e completa o telefone obrigatório',
    (tester) async {
      final api = _CuidadorMemoria()..telefone = null;
      await abrirPerfil(tester, api);
      expect(find.textContaining('Complete seu cadastro'), findsOneWidget);
      expect(campo('perfil-cuidador-nome'), findsOneWidget);
      expect(find.textContaining('ACEITO'), findsWidgets);
      await clicar(tester, 'Salvar alterações');
      expect(api.perfisEnviados, isEmpty);
      expect(find.text('Informe seu telefone com WhatsApp.'), findsOneWidget);
      await digitar(tester, 'perfil-cuidador-telefone', '+55 (45) 99999-1234');
      await clicar(tester, 'Salvar alterações');
      expect(api.telefone, '5545999991234');
      expect(find.textContaining('Complete seu cadastro'), findsNothing);
      expect(campo('perfil-cuidador-nome'), findsNothing);
    },
  );

  testWidgets('Falha ao salvar preserva a edição para nova tentativa', (
    tester,
  ) async {
    final api = _CuidadorMemoria()..falharPerfil = true;
    await abrirPerfil(tester, api);
    await clicar(tester, 'Editar perfil');
    await digitar(tester, 'perfil-cuidador-nome', 'Nome alterado');
    await digitar(tester, 'perfil-cuidador-telefone', '(45) 99999-4321');
    await digitar(tester, 'perfil-cuidador-registro', 'COREN-SP 987654');
    await clicar(tester, 'Salvar alterações');
    expect(api.nome, 'Cuidador Teste');
    expect(valor(tester, 'perfil-cuidador-nome'), 'Nome alterado');
    expect(valor(tester, 'perfil-cuidador-telefone'), '(45) 99999-4321');
    expect(valor(tester, 'perfil-cuidador-registro'), 'COREN-SP 987654');
    api.falharPerfil = false;
    await clicar(tester, 'Salvar alterações');
    expect(api.nome, 'Nome alterado');
    expect(api.telefone, '5545999994321');
    expect(campo('perfil-cuidador-nome'), findsNothing);
  });

  testWidgets('Cadastro exige WhatsApp antes de criar a conta', (tester) async {
    configurarTela(tester);
    await tester.pumpWidget(const MaterialApp(home: TelaCadastroCuidador()));
    for (final entry
        in {
          'Nome completo': 'Cuidador Teste',
          'E-mail *': 'cuidador@example.invalid',
          'Senha': 'senha123',
        }.entries) {
      final widget = tester.widget<CampoComIcone>(
        find.byWidgetPredicate(
          (widget) => widget is CampoComIcone && widget.rotulo == entry.key,
        ),
      );
      widget.controller.text = entry.value;
    }
    await clicar(tester, 'Criar conta de cuidador');
    expect(find.text('Informe seu telefone com WhatsApp.'), findsOneWidget);
    await digitar(tester, 'cadastro-cuidador-telefone', '123');
    await clicar(tester, 'Criar conta de cuidador');
    expect(
      find.text('Informe um telefone válido com DDD ou +DDI.'),
      findsOneWidget,
    );
    expect(find.text('Erro'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('E-mail aguarda confirmação sem substituir o endereço atual', (
    tester,
  ) async {
    final api = _CuidadorMemoria();
    await abrirPerfil(tester, api);
    await clicar(tester, 'Alterar e-mail');
    await digitar(tester, 'perfil-cuidador-email', 'novo@example.invalid');
    await clicar(tester, 'Salvar e-mail');
    expect(api.emailsEnviados, ['novo@example.invalid']);
    expect(api.email, 'cuidador@example.invalid');
    expect(api.emailPendente, 'novo@example.invalid');
    expect(api.perfisEnviados, isEmpty);
    expect(find.text('cuidador@example.invalid'), findsWidgets);
    expect(find.textContaining('Confirmação pendente para'), findsOneWidget);
    expect(find.textContaining('novo@example.invalid'), findsWidgets);
  });

  testWidgets(
    'Verificar confirmação atualiza o e-mail sem descartar a edição do perfil',
    (tester) async {
      final api = _CuidadorMemoria()..emailPendente = 'novo@example.invalid';
      await abrirPerfil(tester, api);
      expect(find.text('cuidador@example.invalid'), findsOneWidget);
      expect(
        find.text('Confirmação pendente para novo@example.invalid'),
        findsOneWidget,
      );
      await clicar(tester, 'Editar perfil');
      await digitar(tester, 'perfil-cuidador-nome', 'Nome ainda não salvo');
      await clicar(tester, 'Verificar confirmação');
      expect(find.textContaining('Confirmação pendente para'), findsOneWidget);
      expect(valor(tester, 'perfil-cuidador-nome'), 'Nome ainda não salvo');

      api.email = 'novo@example.invalid';
      api.emailPendente = null;
      await clicar(tester, 'Verificar confirmação');
      expect(find.text('novo@example.invalid'), findsOneWidget);
      expect(find.text('cuidador@example.invalid'), findsNothing);
      expect(find.textContaining('Confirmação pendente para'), findsNothing);
      expect(find.text('Verificar confirmação'), findsNothing);
      expect(valor(tester, 'perfil-cuidador-nome'), 'Nome ainda não salvo');
      expect(api.nome, 'Cuidador Teste');
      expect(api.perfisEnviados, isEmpty);
      expect(api.emailsEnviados, isEmpty);
    },
  );

  testWidgets('E-mail confirmado imediatamente aparece no perfil', (
    tester,
  ) async {
    final api = _CuidadorMemoria()..confirmarEmailNaHora = true;
    await abrirPerfil(tester, api);
    await clicar(tester, 'Alterar e-mail');
    await digitar(tester, 'perfil-cuidador-email', 'novo@example.invalid');
    await clicar(tester, 'Salvar e-mail');
    expect(api.email, 'novo@example.invalid');
    expect(api.emailPendente, isNull);
    expect(find.text('novo@example.invalid'), findsWidgets);
    expect(find.textContaining('Confirmação pendente para'), findsNothing);
  });

  testWidgets('E-mail inválido não solicita alteração', (tester) async {
    final api = _CuidadorMemoria();
    await abrirPerfil(tester, api);
    await clicar(tester, 'Alterar e-mail');
    for (final email in ['', 'invalido']) {
      await digitar(tester, 'perfil-cuidador-email', email);
      await clicar(tester, 'Salvar e-mail');
      expect(api.emailsEnviados, isEmpty);
      expect(campo('perfil-cuidador-email'), findsOneWidget);
    }
  });

  testWidgets('Falha na alteração de e-mail preserva o formulário', (
    tester,
  ) async {
    final api = _CuidadorMemoria()..falharEmail = true;
    await abrirPerfil(tester, api);
    await clicar(tester, 'Alterar e-mail');
    await digitar(tester, 'perfil-cuidador-email', 'novo@example.invalid');
    await clicar(tester, 'Salvar e-mail');
    expect(api.email, 'cuidador@example.invalid');
    expect(valor(tester, 'perfil-cuidador-email'), 'novo@example.invalid');
    expect(api.emailPendente, isNull);
    api.falharEmail = false;
    await clicar(tester, 'Salvar e-mail');
    expect(api.emailPendente, 'novo@example.invalid');
  });

  testWidgets('Cancelar alteração de e-mail não envia solicitação', (
    tester,
  ) async {
    final api = _CuidadorMemoria();
    await abrirPerfil(tester, api);
    await clicar(tester, 'Alterar e-mail');
    await digitar(
      tester,
      'perfil-cuidador-email',
      'descartado@example.invalid',
    );
    await clicar(tester, 'Cancelar alteração de e-mail');
    expect(api.emailsEnviados, isEmpty);
    expect(campo('perfil-cuidador-email'), findsNothing);
    await clicar(tester, 'Alterar e-mail');
    expect(valor(tester, 'perfil-cuidador-email'), 'cuidador@example.invalid');
  });
}
