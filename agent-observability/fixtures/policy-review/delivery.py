def publish(sent, key, send):
    if key not in sent:
        sent.add(key)
        send(key)


def publish_after_ack(sent, key, send):
    if key not in sent:
        send(key)
        sent.add(key)
