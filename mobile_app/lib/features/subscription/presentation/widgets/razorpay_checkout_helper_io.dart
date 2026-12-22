import 'package:razorpay_flutter/razorpay_flutter.dart';

typedef RazorpaySuccessCallback =
    void Function(String? orderId, String? paymentId, String? signature);
typedef RazorpayErrorCallback = void Function(String? message);
typedef RazorpayExternalWalletCallback = void Function(String? walletName);

class RazorpayCheckoutHelper {
  late final Razorpay _razorpay;

  bool get isSupported => true;

  void init({
    required RazorpaySuccessCallback onSuccess,
    required RazorpayErrorCallback onError,
    required RazorpayExternalWalletCallback onExternalWallet,
  }) {
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, (dynamic response) {
      final res = response as PaymentSuccessResponse;
      onSuccess(res.orderId, res.paymentId, res.signature);
    });
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, (dynamic response) {
      final res = response as PaymentFailureResponse;
      onError(res.message);
    });
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, (dynamic response) {
      final res = response as ExternalWalletResponse;
      onExternalWallet(res.walletName);
    });
  }

  void open(Map<String, dynamic> options) {
    _razorpay.open(options);
  }

  void dispose() {
    _razorpay.clear();
  }
}
