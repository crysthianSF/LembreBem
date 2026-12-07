String? normalizarTelefoneWhatsApp(String? valor) {
  final texto = valor?.trim() ?? '';
  if (!RegExp(r'^\+?[0-9\s().-]+$').hasMatch(texto)) {
    return null;
  }
  final digitos = texto.replaceAll(RegExp(r'\D'), '');
  String telefone;
  if (texto.startsWith('+')) {
    telefone = digitos;
  } else if (digitos.length == 10 || digitos.length == 11) {
    if (digitos.startsWith('0')) return null;
    telefone = '55$digitos';
  } else if (digitos.length >= 12 && digitos.length <= 15) {
    telefone = digitos;
  } else {
    return null;
  }
  return RegExp(r'^[1-9][0-9]{7,14}$').hasMatch(telefone) ? telefone : null;
}

String? validarTelefoneWhatsApp(String? valor) {
  if (valor == null || valor.trim().isEmpty) {
    return 'Informe seu telefone com WhatsApp.';
  }
  if (normalizarTelefoneWhatsApp(valor) == null) {
    return 'Informe um telefone válido com DDD ou +DDI.';
  }
  return null;
}
