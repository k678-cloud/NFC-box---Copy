class Result<T> {
  const Result._(this.data, this.error);

  factory Result.success(T data) => Result._(data, null);
  factory Result.failure(String message, {T? data}) => Result._(data, message);

  final T? data;
  final String? error;

  bool get isSuccess => error == null;
  String get message => error ?? 'ok';
}
