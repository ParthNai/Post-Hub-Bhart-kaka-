typedef RazorpaySuccessCallback =
    void Function(String? orderId, String? paymentId, String? signature);
typedef RazorpayErrorCallback = void Function(String? message);
typedef RazorpayExternalWalletCallback = void Function(String? walletName);

class RazorpayCheckoutHelper {
  RazorpaySuccessCallback? _onErrorSuccessUnused;
  RazorpayErrorCallback? _onError;

  bool get isSupported => false;

  void init({
    required RazorpaySuccessCallback onSuccess,
    required RazorpayErrorCallback onError,
    required RazorpayExternalWalletCallback onExternalWallet,
  }) {
    _onErrorSuccessUnused = onSuccess;
    _onError = onError;
    // Unused callbacks on web stub.
    assert(_onErrorSuccessUnused != null);
  }

  void open(Map<String, dynamic> options) {
    _onError?.call(
      'In-app Razorpay checkout is supported on the Android/iOS app. Use UPI or WhatsApp support to activate your plan on Web.',
    );
  }

  void dispose() {
    _onErrorSuccessUnused = null;
    _onError = null;
  }
}
