// Pagina di accesso: email e password (entra, nuovo account, password
// dimenticata) o Google. Senza account l'app non parte.

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'cloud.dart';
import 'mascotte.dart';
import 'onboarding.dart' show AvvisoSalute;
import 'sprite.dart';
import 'tema.dart';

class PaginaAccesso extends StatefulWidget {
  const PaginaAccesso({super.key, required this.cloud});
  final Cloud cloud;

  @override
  State<PaginaAccesso> createState() => _PaginaAccessoState();
}

class _PaginaAccessoState extends State<PaginaAccesso> {
  final _form = GlobalKey<FormState>();
  final nome = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  bool nuovo = false;
  bool vedi = false;
  bool lavoro = false;
  String? errore, info;

  @override
  void dispose() {
    nome.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> _fai(Future<void> Function() f) async {
    FocusScope.of(context).unfocus();
    setState(() {
      lavoro = true;
      errore = null;
      info = null;
    });
    try {
      await f();
    } on ErroreCloud catch (e) {
      errore = e.messaggio;
    } catch (e) {
      errore = 'Accesso non riuscito: $e';
    } finally {
      if (mounted) setState(() => lavoro = false);
    }
  }

  void _entra() {
    if (!(_form.currentState?.validate() ?? false)) return;
    _fai(() async {
      if (nuovo) {
        await widget.cloud.registrati(nome.text, email.text, password.text);
      } else {
        await widget.cloud.accediEmail(email.text, password.text);
      }
    });
  }

  void _recupera() {
    final e = email.text.trim();
    if (!e.contains('@')) {
      setState(() {
        errore = 'Scrivi la tua email qui sopra e ti mando il link per cambiare la password.';
        info = null;
      });
      return;
    }
    _fai(() async {
      await widget.cloud.recuperaPassword(e);
      info = 'Fatto! Se $e ha un account, trovi una mail con il link per scegliere una password nuova (guarda anche nello spam).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final testo = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _form,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('APPPALE',
                      textAlign: TextAlign.center,
                      style: Arcade.titolo(30).copyWith(height: 1.2, shadows: const [Shadow(color: Arcade.rosso, offset: Offset(4, 4))])),
                  const SizedBox(height: 6),
                  Text('ARCADE', textAlign: TextAlign.center, style: Arcade.titolo(13, color: Arcade.ciano)),
                  const SizedBox(height: 20),
                  const Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    SpriteEsercizio(esercizioId: 'back_squat_high_bar', lato: 84),
                    SizedBox(width: 8),
                    Mascotte(lato: 68, umore: Umore.festa),
                  ]),
                  const SizedBox(height: 16),
                  Lampeggiante(
                    child: Text(nuovo ? 'NUOVO GIOCATORE' : 'INSERISCI GETTONE', textAlign: TextAlign.center, style: Arcade.titolo(11)),
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('ENTRA')),
                      ButtonSegment(value: true, label: Text('NUOVO ACCOUNT')),
                    ],
                    selected: {nuovo},
                    showSelectedIcon: false,
                    onSelectionChanged: lavoro
                        ? null
                        : (v) => setState(() {
                              nuovo = v.first;
                              errore = null;
                              info = null;
                            }),
                  ),
                  const SizedBox(height: 16),
                  if (nuovo) ...[
                    TextFormField(
                      key: const ValueKey('campo-nome'),
                      controller: nome,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'Come ti chiami', prefixIcon: Icon(Icons.badge_outlined)),
                      validator: (v) => (v ?? '').trim().isEmpty ? 'Dimmi almeno il nome' : null,
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    key: const ValueKey('campo-email'),
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.alternate_email)),
                    validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Email non valida',
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const ValueKey('campo-password'),
                    controller: password,
                    obscureText: !vedi,
                    autofillHints: [nuovo ? AutofillHints.newPassword : AutofillHints.password],
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _entra(),
                    decoration: InputDecoration(
                      labelText: 'Password',
                      helperText: nuovo ? 'Almeno 6 caratteri' : null,
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        tooltip: vedi ? 'Nascondi' : 'Mostra',
                        icon: Icon(vedi ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setState(() => vedi = !vedi),
                      ),
                    ),
                    validator: (v) => (v ?? '').length < 6 ? 'Almeno 6 caratteri' : null,
                  ),
                  if (errore != null) Riquadro(accento: Arcade.rosso, child: Text(errore!)),
                  if (info != null) Riquadro(accento: Arcade.verde, child: Text(info!)),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: lavoro ? null : _entra,
                    child: Text(lavoro ? 'UN ATTIMO…' : (nuovo ? 'CREA ACCOUNT ▶' : 'ENTRA ▶')),
                  ),
                  if (!nuovo)
                    TextButton(onPressed: lavoro ? null : _recupera, child: const Text('Password dimenticata?')),
                  const SizedBox(height: 8),
                  Row(children: [
                    const Expanded(child: Divider()),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('OPPURE', style: Arcade.titolo(8, color: Arcade.muted))),
                    const Expanded(child: Divider()),
                  ]),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: lavoro ? null : () => _fai(() => widget.cloud.accediGoogle()),
                    icon: const Icon(Icons.g_mobiledata, size: 28),
                    label: const Text('ENTRA CON GOOGLE'),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Piano e diario si salvano sul tuo account: li ritrovi se cambi telefono e li cancelli quando vuoi dal profilo.',
                    textAlign: TextAlign.center,
                    style: testo.bodySmall?.copyWith(color: Arcade.muted),
                  ),
                  const SizedBox(height: 8),
                  const AvvisoSalute(),
                  TextButton(
                    onPressed: () => launchUrl(Uri.parse(urlPrivacy), mode: LaunchMode.externalApplication),
                    child: const Text('Informativa sulla privacy'),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
