import 'package:lembrebem/backend/supabase_backend.dart';
import 'package:lembrebem/backend/telefone_whatsapp.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';

class CuidadorApi {
  CuidadorApi({SupabaseClient? client}) : _clientOverride = client;

  final SupabaseClient? _clientOverride;
  SupabaseClient get _client => _clientOverride ?? SupabaseBackend.client;
  static const Duration _timeout = Duration(seconds: 10);

  SupabaseQuerySchema get _app => _client.schema('app');
  Future<Map<String, dynamic>?> buscarCuidadorAtual() => _buscarCuidadorAtual();

  Future<Map<String, dynamic>> verificarAlteracaoEmail() async {
    final perfil = await _buscarCuidadorAtual(exigirEmailAtualizado: true);
    if (perfil == null) {
      throw StateError('Perfil do cuidador não encontrado.');
    }
    return {
      'email': perfil['email'],
      'email_pendente': perfil['email_pendente'],
    };
  }

  Future<Map<String, dynamic>?> _buscarCuidadorAtual({
    bool exigirEmailAtualizado = false,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      return null;
    }

    final response = await _app
        .from('cuidadores')
        .select()
        .eq('id', user.id)
        .maybeSingle()
        .timeout(_timeout);

    if (response == null) {
      return null;
    }
    final perfil = Map<String, dynamic>.from(response as Map);
    final User usuario;
    try {
      usuario = await _buscarUsuarioConfirmado(user.id);
    } catch (_) {
      if (exigirEmailAtualizado) rethrow;
      return {...perfil, 'email_pendente': _dadosEmail(user)['email_pendente']};
    }
    final atualizado = {...perfil, ..._dadosEmail(usuario)};
    final email = usuario.email;
    if (email != null &&
        email != perfil['email'] &&
        normalizarTelefoneWhatsApp('+${perfil['telefone'] ?? ''}') != null) {
      try {
        await _app
            .from('cuidadores')
            .update({'email': email})
            .eq('id', user.id)
            .timeout(_timeout);
      } catch (_) {
        return atualizado;
      }
    }
    return atualizado;
  }

  Future<User> _buscarUsuarioConfirmado(String id) async {
    final response = await _client.auth.getUser().timeout(_timeout);
    final usuario = response.user;
    if (usuario == null || usuario.id != id) {
      throw StateError('Não foi possível confirmar o usuário autenticado.');
    }
    return usuario;
  }

  Map<String, dynamic> _dadosEmail(User usuario) {
    final pendente = usuario.newEmail;
    return {
      'email': usuario.email,
      'email_pendente':
          pendente == null || pendente.isEmpty || pendente == usuario.email
              ? null
              : pendente,
    };
  }

  Future<Map<String, dynamic>> solicitarAlteracaoEmail({
    required String email,
  }) async {
    final endereco = email.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(endereco)) {
      throw ArgumentError('Informe um e-mail válido.');
    }
    final user = _client.auth.currentUser;
    if (user == null) {
      throw StateError('Nenhum usuario autenticado.');
    }
    final response = await _client.auth
        .updateUser(UserAttributes(email: endereco))
        .timeout(_timeout);
    final usuario = response.user;
    if (usuario == null || usuario.id != user.id) {
      throw StateError('Não foi possível solicitar a alteração de e-mail.');
    }
    return _dadosEmail(usuario);
  }

  Future<void> registrarCuidador({
    required String nome,
    required String email,
    required String telefone,
    String? registroProfissional,
  }) async {
    final telefoneNormalizado = _telefoneValido(telefone);
    final user = _client.auth.currentUser;
    if (user == null) {
      throw StateError('Nenhum usuario autenticado.');
    }

    await _app
        .from('cuidadores')
        .upsert({
          'id': user.id,
          'nome': nome,
          'email': email,
          'telefone': telefoneNormalizado,
          'registro_profissional': registroProfissional,
        })
        .timeout(_timeout);
  }

  Future<Map<String, dynamic>> atualizarPerfil({
    required String nome,
    required String telefone,
    String? registroProfissional,
  }) async {
    final nomeFormatado = nome.trim();
    if (nomeFormatado.isEmpty) {
      throw ArgumentError('Informe seu nome.');
    }
    final telefoneNormalizado = _telefoneValido(telefone);
    final registro = registroProfissional?.trim();
    final user = _client.auth.currentUser;
    if (user == null) {
      throw StateError('Nenhum usuario autenticado.');
    }
    final usuario = await _buscarUsuarioConfirmado(user.id);
    final perfil = await _app
        .from('cuidadores')
        .update({
          if (usuario.email != null) 'email': usuario.email,
          'nome': nomeFormatado,
          'telefone': telefoneNormalizado,
          'registro_profissional':
              registro == null || registro.isEmpty ? null : registro,
        })
        .eq('id', user.id)
        .select('id,nome,email,telefone,registro_profissional')
        .maybeSingle()
        .timeout(_timeout);
    if (perfil == null) {
      throw StateError('Não foi possível atualizar o perfil do cuidador.');
    }
    return {...Map<String, dynamic>.from(perfil), ..._dadosEmail(usuario)};
  }

  String _telefoneValido(String telefone) {
    final normalizado = normalizarTelefoneWhatsApp(telefone);
    if (normalizado == null) {
      throw ArgumentError(validarTelefoneWhatsApp(telefone));
    }
    return normalizado;
  }

  Future<void> vincularPaciente({required String codigo}) async {
    await _app
        .rpc('vincular_paciente', params: {'codigo': codigo})
        .timeout(_timeout);
  }

  Future<List<Map<String, dynamic>>> listarPacientes() async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw StateError('Nenhum usuario autenticado.');
    }

    final vinculos = await _app
        .from('cuidador_pacientes')
        .select('paciente_id, vinculado_em')
        .eq('cuidador_id', user.id)
        .timeout(_timeout);

    final ids =
        (vinculos as List)
            .map((v) => (v as Map)['paciente_id']?.toString())
            .whereType<String>()
            .toList();

    if (ids.isEmpty) {
      return const [];
    }

    final pacientes = await _app
        .from('usuarios')
        .select()
        .inFilter('id', ids)
        .timeout(_timeout);

    return (pacientes as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<void> desvincularPaciente({required String pacienteId}) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw StateError('Nenhum usuario autenticado.');
    }

    await _app
        .from('cuidador_pacientes')
        .delete()
        .eq('cuidador_id', user.id)
        .eq('paciente_id', pacienteId)
        .timeout(_timeout);
  }

  Future<List<Map<String, dynamic>>> listarDosesDeHoje({
    required String pacienteId,
  }) async {
    final inicio = DateTime.now();
    final inicioDia = DateTime(inicio.year, inicio.month, inicio.day);
    final fimDia = inicioDia.add(const Duration(days: 1));

    final response = await _app
        .from('registro_doses')
        .select()
        .eq('usuario_id', pacienteId)
        .gte('horario_previsto', inicioDia.toIso8601String())
        .lt('horario_previsto', fimDia.toIso8601String())
        .order('horario_previsto', ascending: true)
        .timeout(_timeout);

    return (response as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> listarDosesPeriodo({
    required String pacienteId,
    required int dias,
  }) async {
    final agora = DateTime.now();
    final inicio = DateTime(
      agora.year,
      agora.month,
      agora.day,
    ).subtract(Duration(days: dias - 1));

    final response = await _app
        .from('registro_doses')
        .select()
        .eq('usuario_id', pacienteId)
        .gte('horario_previsto', inicio.toIso8601String())
        .order('horario_previsto', ascending: true)
        .timeout(_timeout);

    return (response as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> adesaoSemanal({
    required String pacienteId,
  }) async {
    final doses = await listarDosesPeriodo(pacienteId: pacienteId, dias: 7);
    const rotulos = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sab', 'Dom'];

    final porDia = <int, List<Map<String, dynamic>>>{};
    for (final dose in doses) {
      final horario = DateTime.tryParse(
        dose['horario_previsto']?.toString() ?? '',
      );
      if (horario == null) {
        continue;
      }
      porDia.putIfAbsent(horario.weekday, () => []).add(dose);
    }

    return List.generate(7, (i) {
      final weekday = i + 1;
      final dosesDia = porDia[weekday] ?? const [];
      if (dosesDia.isEmpty) {
        return {'dia': rotulos[i], 'taxa': null};
      }
      final tomadas =
          dosesDia
              .where(
                (d) => d['status'] == 'tomada' || d['status'] == 'atrasada',
              )
              .length;
      return {
        'dia': rotulos[i],
        'taxa': ((tomadas / dosesDia.length) * 100).round(),
      };
    });
  }

  Future<String> emitirConviteCuidador({required String cuidadorId}) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw StateError('Usuário precisa estar autenticado como paciente.');
    }

    final random = Random.secure();
    final bytes = List<int>.generate(32, (i) => random.nextInt(256));

    final tokenOriginal = base64UrlEncode(bytes);

    final tokenHash = sha256.convert(utf8.encode(tokenOriginal)).toString();

    await _app
        .rpc(
          'emitir_convite_paciente',
          params: {'p_cuidador_id': cuidadorId, 'p_token_hash': tokenHash},
        )
        .timeout(_timeout);

    return tokenOriginal;
  }

  Future<void> aceitarConvitePaciente({required String tokenRecebido}) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw StateError('Cuidador precisa estar autenticado.');
    }

    final tokenHash =
        sha256.convert(utf8.encode(tokenRecebido.trim())).toString();

    await _app
        .rpc('consumir_convite_cuidador', params: {'p_token_hash': tokenHash})
        .timeout(_timeout);
  }
}
