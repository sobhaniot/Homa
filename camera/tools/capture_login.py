"""فرم محلی ورود دوربین؛ رمز فقط در حافظه نگهداری می‌شود."""
import contextlib
import subprocess
import sys
import threading
import tkinter as tk
from tkinter import messagebox
import capture_v380

root = tk.Tk()
root.title('Homa Camera - Local login')
root.geometry('480x300')
tk.Label(root, text='V380 camera: 192.168.1.14', font=('Segoe UI',14)).pack(pady=12)
tk.Label(root, text='Local camera username (not cloud account)').pack()
username = tk.Entry(root, width=38)
username.insert(0,'admin')
username.pack(pady=5)
tk.Label(root, text='Local camera password (kept in memory only)').pack()
password = tk.Entry(root, show='*', width=38)
password.pack(pady=5)
status = tk.StringVar(value='Enter the camera credentials and click Capture.')
tk.Label(root, textvariable=status, wraplength=450).pack(pady=8)

def complete(success, message):
    status.set(message)
    button.config(state='normal')
    if success:
        messagebox.showinfo('Camera capture',message)

def capture():
    user, secret = username.get(), password.get()
    password.delete(0,tk.END)
    button.config(state='disabled')
    status.set('Connecting and capturing for 15 seconds...')
    def work():
        try:
            sys.argv = [__file__,'--seconds','15']
            with (capture_v380.ROOT/'reports'/'capture-status.txt').open('w',encoding='utf-8') as log:
                with contextlib.redirect_stdout(log), contextlib.redirect_stderr(log):
                    capture_v380.main(password_override=secret,username_override=user)
            result = subprocess.run(['C:/ffmpeg/bin/ffmpeg.exe','-y','-f','h264','-i',
                str(capture_v380.ROOT/'reports'/'capture.h264'),'-frames:v','1',
                str(capture_v380.ROOT/'reports'/'snapshot.jpg')],capture_output=True,timeout=30)
            if result.returncode:
                raise RuntimeError('Video decoding failed; see capture-status.txt')
            root.after(0,complete,True,'Image saved: F:/Homa/camera/reports/snapshot.jpg')
        except BaseException as error:
            root.after(0,complete,False,str(error))
    threading.Thread(target=work,daemon=True).start()

button = tk.Button(root,text='Capture',command=capture,width=24)
button.pack(pady=8)
password.focus_set()
root.mainloop()
