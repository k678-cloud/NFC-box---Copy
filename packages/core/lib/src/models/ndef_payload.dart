enum NdefPayloadType {
  text,
  uri,
  phone,
  email,
  contact,
  wifi,
  custom,
}

class NdefPayload {
  const NdefPayload(this.type, this.data);

  final NdefPayloadType type;
  final Map<String, Object?> data;

  factory NdefPayload.text(String text) =>
      NdefPayload(NdefPayloadType.text, {'text': text});

  factory NdefPayload.uri(String uri) =>
      NdefPayload(NdefPayloadType.uri, {'uri': uri});

  factory NdefPayload.phone(String number) =>
      NdefPayload(NdefPayloadType.phone, {'number': number});

  factory NdefPayload.email(String email, {String? subject, String? body}) =>
      NdefPayload(NdefPayloadType.email, {
        'email': email,
        if (subject != null) 'subject': subject,
        if (body != null) 'body': body,
      });

  factory NdefPayload.wifi({
    required String ssid,
    required String password,
    String? authType,
  }) =>
      NdefPayload(NdefPayloadType.wifi, {
        'ssid': ssid,
        'password': password,
        if (authType != null) 'authType': authType,
      });

  factory NdefPayload.contact({
    required String name,
    String? phone,
    String? email,
  }) =>
      NdefPayload(NdefPayloadType.contact, {
        'name': name,
        if (phone != null) 'phone': phone,
        if (email != null) 'email': email,
      });

  factory NdefPayload.custom(Map<String, Object?> data) =>
      NdefPayload(NdefPayloadType.custom, data);

  String summary() {
    switch (type) {
      case NdefPayloadType.text:
        return 'Text: ${data['text']}';
      case NdefPayloadType.uri:
        return 'URL: ${data['uri']}';
      case NdefPayloadType.phone:
        return 'Call: ${data['number']}';
      case NdefPayloadType.email:
        return 'Email: ${data['email']}';
      case NdefPayloadType.contact:
        return 'Contact: ${data['name']}';
      case NdefPayloadType.wifi:
        return 'Wi‑Fi: ${data['ssid']}';
      case NdefPayloadType.custom:
        return 'Custom payload';
    }
  }
}
