import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lembrebem/backend/cuidador_api.dart';
import 'package:lembrebem/backend/telefone_whatsapp.dart';
import 'package:lembrebem/telas/tela_cadastro_cuidador.dart';
import 'package:lembrebem/telas/tela_cuidador_painel.dart';
import 'package:lembrebem/widgets/componentes.dart';

class _CuidadorMemoria extends CuidadorApi {
  String? telefone;
  bool falhar = false;
  final enviados = <String>[];

  @override
  Future<Map<String, dynamic>?> buscarCuidadorAtual() async => {
    'id': 'cuidador',
    'nome': 'Cuidador Teste',
    'telefone': telefone,
  };
  @override
  Future<List<Map<String, dynamic>>> listarPacientes() async => [];
  @override
  Future<void> atualizarTelefone({required String telefone}) async {
    enviados.add(telefone);
    if (falhar) throw StateError('Falha simulada');
    this.telefone = normalizarTelefoneWhatsApp(telefone);
  }
}

void main() {
  void configurarTela(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  Finder campo(Key key) => find.descendant(
    of: find.byKey(key),
    matching: find.byType(TextFormField),
  );

  testWidgets('Perfil permite editar WhatsApp existente preservando DDI', (
    tester,
  ) async {
    configurarTela(tester);
    final api = _CuidadorMemoria()..telefone = '12025550123';
    await tester.pumpWidget(
      MaterialApp(home: TelaCuidadorPainel(cuidadorApi: api)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Meu Perfil'));
    await tester.pumpAndSettle();
    final telefone = campo(const Key('perfil-cuidador-telefone'));
    expect(
      tester.widget<TextFormField>(telefone).controller!.text,
      '+12025550123',
    );
    await tester.enterText(telefone, '+1 202-555-0456');
    tester
        .widget<BotaoPrimario>(
          find.widgetWithText(BotaoPrimario, 'Salvar telefone'),
        )
        .onPressed!();
    await tester.pumpAndSettle();
    expect(api.telefone, '12025550456');
    expect(find.textContaining('Complete seu cadastro'), findsNothing);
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
    final botao = tester.widget<BotaoPrimario>(
      find.widgetWithText(BotaoPrimario, 'Criar conta de cuidador'),
    );
    botao.onPressed!();
    await tester.pump();
    expect(find.text('Informe seu telefone com WhatsApp.'), findsOneWidget);
    final telefone = campo(const Key('cadastro-cuidador-telefone'));
    await tester.enterText(telefone, '123');
    botao.onPressed!();
    await tester.pump();
    expect(
      find.text('Informe um telefone válido com DDD ou +DDI.'),
      findsOneWidget,
    );
    expect(find.text('Erro'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Cuidador antigo completa telefone obrigatório no perfil', (
    tester,
  ) async {
    configurarTela(tester);
    final api = _CuidadorMemoria();
    await tester.pumpWidget(
      MaterialApp(home: TelaCuidadorPainel(cuidadorApi: api)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Complete seu cadastro'), findsOneWidget);
    final botao = tester.widget<BotaoPrimario>(
      find.widgetWithText(BotaoPrimario, 'Salvar telefone'),
    );
    botao.onPressed!();
    await tester.pumpAndSettle();
    expect(api.enviados, isEmpty);
    expect(find.text('Informe seu telefone com WhatsApp.'), findsOneWidget);
    await tester.enterText(
      campo(const Key('perfil-cuidador-telefone')),
      '+55 (45) 99999-1234',
    );
    botao.onPressed!();
    await tester.pumpAndSettle();
    expect(api.enviados, ['+55 (45) 99999-1234']);
    expect(api.telefone, '5545999991234');
    expect(find.textContaining('Complete seu cadastro'), findsNothing);
    expect(find.text('Telefone atualizado.'), findsOneWidget);
    expect(find.textContaining('envie ACEITO'), findsOneWidget);
  });

  testWidgets('Falha ao salvar preserva número e permite tentar novamente', (
    tester,
  ) async {
    configurarTela(tester);
    final api = _CuidadorMemoria()..falhar = true;
    await tester.pumpWidget(
      MaterialApp(home: TelaCuidadorPainel(cuidadorApi: api)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      campo(const Key('perfil-cuidador-telefone')),
      '(45) 99999-4321',
    );
    tester
        .widget<BotaoPrimario>(
          find.widgetWithText(BotaoPrimario, 'Salvar telefone'),
        )
        .onPressed!();
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Não foi possível salvar o telefone'),
      findsOneWidget,
    );
    expect(find.textContaining('Complete seu cadastro'), findsOneWidget);
    expect(find.text('Telefone atualizado.'), findsNothing);
    expect(
      tester
          .widget<TextFormField>(campo(const Key('perfil-cuidador-telefone')))
          .controller!
          .text,
      '(45) 99999-4321',
    );
    api.falhar = false;
    tester
        .widget<BotaoPrimario>(
          find.widgetWithText(BotaoPrimario, 'Salvar telefone'),
        )
        .onPressed!();
    await tester.pumpAndSettle();
    expect(api.telefone, '5545999994321');
  });
}
