import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../ui/tinni_style.dart';

/// Owner Treasury (Tinni Star, 2026-12-08).
/// Owner-only screen: the server checks the signed-in app user's email
/// against OWNER_EMAIL and returns 403 for everyone else. Send coins
/// from the Treasury to a user wallet, withdraw coins from a user
/// wallet back into the Treasury, and see the send/withdraw history.
class TreasuryScreen extends StatefulWidget {
  const TreasuryScreen({super.key, required this.state});

  final AppState state;

  @override
  State<TreasuryScreen> createState() => _TreasuryScreenState();
}

class _TreasuryScreenState extends State<TreasuryScreen> {
  bool loading = true;
  bool busy = false;
  bool notOwner = false;
  String? error;
  int balance = 0;
  List<Map<String, dynamic>> transactions = const [];

  final TextEditingController sendUserIdController = TextEditingController();
  final TextEditingController sendAmountController = TextEditingController();
  final TextEditingController withdrawUserIdController =
      TextEditingController();
  final TextEditingController withdrawAmountController =
      TextEditingController();
  String sendWalletType = 'normal';
  String withdrawWalletType = 'normal';

  static const List<DropdownMenuItem<String>> walletTypeItems = [
    DropdownMenuItem(value: 'normal', child: Text('Normal wallet')),
    DropdownMenuItem(value: 'seller', child: Text('Coin Seller wallet')),
    DropdownMenuItem(value: 'merchant', child: Text('Merchant wallet')),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    sendUserIdController.dispose();
    sendAmountController.dispose();
    withdrawUserIdController.dispose();
    withdrawAmountController.dispose();
    super.dispose();
  }

  String _fmt(int value) {
    final text = value.abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
      buffer.write(text[i]);
    }
    return value < 0 ? '-${buffer.toString()}' : buffer.toString();
  }

  String _date(dynamic value) {
    final ms = int.tryParse(value?.toString() ?? '');
    if (ms == null || ms <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}/${two(dt.month)}/${dt.year} '
        '${two(dt.hour)}:${two(dt.minute)}';
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
      notOwner = false;
    });
    try {
      final data = await widget.state.backend.treasuryOverview();
      if (!mounted) return;
      if (data == null) {
        setState(() {
          loading = false;
          error = 'Treasury could not be loaded.';
        });
        return;
      }
      if (data['ok'] != true) {
        final message = data['error']?.toString() ?? '';
        setState(() {
          loading = false;
          notOwner = message.toLowerCase().contains('owner access');
          error = notOwner
              ? null
              : cleanErrorMessage(
                  message,
                  fallback: 'Treasury could not be loaded.',
                );
        });
        return;
      }
      final treasury = data['treasury'];
      final rawTransactions = data['transactions'];
      setState(() {
        balance = treasury is Map
            ? int.tryParse(treasury['balance']?.toString() ?? '') ?? 0
            : 0;
        transactions = rawTransactions is List
            ? rawTransactions
                .whereType<Map>()
                .map((row) => Map<String, dynamic>.from(row))
                .toList(growable: false)
            : const [];
        loading = false;
        error = null;
        notOwner = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = cleanErrorMessage(
          e.toString(),
          fallback: 'Treasury could not be loaded.',
        );
      });
    }
  }

  Future<void> _submit({required bool withdraw}) async {
    if (busy) return;
    final userId = (withdraw
            ? withdrawUserIdController.text
            : sendUserIdController.text)
        .trim();
    final amount = int.tryParse(
      (withdraw ? withdrawAmountController.text : sendAmountController.text)
          .trim(),
    );
    if (userId.isEmpty || amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a user ID and an amount above 0')),
      );
      return;
    }
    setState(() => busy = true);
    final result = withdraw
        ? await widget.state.backend.treasuryWithdraw(
            userId: userId,
            walletType: withdrawWalletType,
            amount: amount,
          )
        : await widget.state.backend.treasurySend(
            userId: userId,
            walletType: sendWalletType,
            amount: amount,
          );
    if (!mounted) return;
    setState(() => busy = false);
    if (result?['ok'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cleanErrorMessage(
              result?['error']?.toString(),
              fallback: withdraw
                  ? 'Treasury withdraw failed.'
                  : 'Treasury send failed.',
            ),
          ),
        ),
      );
      return;
    }
    final treasury = result?['result'] is Map
        ? (result?['result'] as Map)['treasury']
        : null;
    final newBalance = treasury is Map
        ? int.tryParse(treasury['balance']?.toString() ?? '')
        : null;
    if (newBalance != null) {
      setState(() => balance = newBalance);
    }
    if (withdraw) {
      withdrawAmountController.clear();
    } else {
      sendAmountController.clear();
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          withdraw
              ? '${_fmt(amount)} coins withdrawn to Treasury.'
              : '${_fmt(amount)} coins sent from Treasury.',
        ),
      ),
    );
    await _load();
  }

  Widget _transferPanel({
    required String title,
    required String hint,
    required TextEditingController userIdController,
    required TextEditingController amountController,
    required String walletType,
    required ValueChanged<String?> onWalletTypeChanged,
    required String buttonLabel,
    required VoidCallback onSubmit,
  }) {
    return TinniPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(hint, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          TextField(
            key: Key('treasury-${buttonLabel.toLowerCase()}-user-id'),
            controller: userIdController,
            keyboardType: TextInputType.text,
            decoration: const InputDecoration(labelText: 'User ID'),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            key: Key('treasury-${buttonLabel.toLowerCase()}-wallet-type'),
            initialValue: walletType,
            items: walletTypeItems,
            onChanged: onWalletTypeChanged,
            decoration: const InputDecoration(labelText: 'Wallet type'),
          ),
          const SizedBox(height: 10),
          TextField(
            key: Key('treasury-${buttonLabel.toLowerCase()}-amount'),
            controller: amountController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Amount (coins)'),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: Key('treasury-${buttonLabel.toLowerCase()}-submit'),
              onPressed: busy ? null : onSubmit,
              child: Text(buttonLabel),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Treasury')),
        body: TinniBackground(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      if (notOwner)
                        const TinniPanel(
                          child: Text(
                            'Only the app owner can use Treasury.',
                          ),
                        )
                      else if (error != null)
                        TinniPanel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(error!),
                              const SizedBox(height: 10),
                              FilledButton(
                                onPressed: _load,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        )
                      else ...[
                        TinniPanel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Owner Treasury',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${_fmt(balance)} coins',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        _transferPanel(
                          title: 'Send Treasury Coins',
                          hint:
                              'Send Owner Treasury coins to a user wallet.',
                          userIdController: sendUserIdController,
                          amountController: sendAmountController,
                          walletType: sendWalletType,
                          onWalletTypeChanged: (value) {
                            if (value != null) {
                              setState(() => sendWalletType = value);
                            }
                          },
                          buttonLabel: 'Send coins',
                          onSubmit: () => _submit(withdraw: false),
                        ),
                        const SizedBox(height: 12),
                        _transferPanel(
                          title: 'Withdraw Treasury Coins',
                          hint:
                              'Take coins back from a user wallet into the Owner Treasury.',
                          userIdController: withdrawUserIdController,
                          amountController: withdrawAmountController,
                          walletType: withdrawWalletType,
                          onWalletTypeChanged: (value) {
                            if (value != null) {
                              setState(() => withdrawWalletType = value);
                            }
                          },
                          buttonLabel: 'Withdraw coins',
                          onSubmit: () => _submit(withdraw: true),
                        ),
                        const SizedBox(height: 12),
                        TinniPanel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Treasury History',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 8),
                              if (transactions.isEmpty)
                                const Text('No Treasury movements yet.')
                              else
                                ...transactions.map(
                                  (row) => Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${row['type']?.toString() ?? ''} • ${row['user_id']?.toString() ?? ''}',
                                              ),
                                              Text(
                                                '${row['wallet_type']?.toString() ?? 'normal'} • ${_date(row['created_at'])}',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall,
                                              ),
                                            ],
                                          ),
                                        ),
                                        Text(
                                          '${_fmt(int.tryParse(row['amount']?.toString() ?? '') ?? 0)} coins',
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
        ),
      );
}
