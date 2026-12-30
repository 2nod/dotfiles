class Line:
    def __init__(self, controller):
        self.controller = controller
        self.batch = None

    def start(self, batch):
        self.controller.running = True
        self.batch = batch

    def stop(self):
        self.controller.stop()
        self.batch = None

    def on_stopped(self):
        self.stop()
